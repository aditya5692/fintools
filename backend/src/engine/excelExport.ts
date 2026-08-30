import ExcelJS from 'exceljs';
import Decimal from 'decimal.js';

interface ScheduleRow {
    period: number;
    date?: string;
    openingBalance: number;
    payment: number;
    interest: number;
    closingBalance: number;
    openingRou?: number;
    depreciation?: number;
    closingRou?: number;
}

interface ExcelExportOptions {
    title: string;
    termMonths: number;
    monthlyPayment: number;
    discountRate: number;
    initialLiability: number;
    initialROU: number;
    schedule: ScheduleRow[];
    paymentFrequency?: string;
    initialDirectCosts?: number;
    leaseIncentives?: number;
    restorationCosts?: number;
    securityDeposit?: number;
    prepaidRent?: number;
}

export async function generateLeaseExcel(opts: ExcelExportOptions): Promise<Uint8Array> {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Lease Accounting Engine';
    workbook.created = new Date();

    // ---------- Sheet 1: Summary ----------
    const summarySheet = workbook.addWorksheet('Summary', { properties: { tabColor: { argb: '4F46E5' } } });

    summarySheet.columns = [
        { header: 'Parameter', key: 'param', width: 35 },
        { header: 'Value', key: 'value', width: 25 },
    ];

    const summaryData = [
        { param: 'Contract Title', value: opts.title }, // B2
        { param: 'Lease Term (Periods)', value: opts.schedule.length }, // B3
        { param: 'Payment Amount', value: opts.monthlyPayment }, // B4
        { param: 'Payment Frequency', value: opts.paymentFrequency || 'MONTHLY' }, // B5
        { param: 'Discount Rate (IBR)', value: `${opts.discountRate}%` }, // B6
        { param: 'Initial Direct Costs', value: opts.initialDirectCosts || 0 }, // B7
        { param: 'Lease Incentives', value: opts.leaseIncentives || 0 }, // B8
        { param: 'Restoration Costs', value: opts.restorationCosts || 0 }, // B9
        { param: 'Security Deposit (Gross)', value: opts.securityDeposit || 0 }, // B10
        { param: 'Prepaid Rent (from Deposit)', value: opts.prepaidRent || 0 }, // B11
        { param: 'Initial Lease Liability', value: opts.initialLiability }, // B12
        { param: 'Initial ROU Asset', value: { formula: 'B12+B7+B9-B8+B11', result: opts.initialROU } as any }, // B13
    ];

    summaryData.forEach(row => summarySheet.addRow(row));

    summarySheet.addRow({}); // Blank row

    // Formula Annotations
    summarySheet.addRow({ param: '--- Auditor Formula Trace ---', value: '' });
    summarySheet.addRow({ param: 'Right-of-Use (ROU) Asset =', value: 'Initial Lease Liability + Initial Direct Costs + Restoration Costs - Lease Incentives + Prepaid Rent Unwinding' });
    summarySheet.addRow({ param: 'Initial Lease Liability =', value: 'Net Present Value (NPV) of future lease payments discounted at IBR' });

    summarySheet.getRow(summaryData.length + 3).font = { bold: true };
    summarySheet.getRow(summaryData.length + 4).font = { italic: true };
    summarySheet.getRow(summaryData.length + 5).font = { italic: true };

    // Style header
    summarySheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: '0F172A' } };
    });

    // ---------- Sheet 2: Amortization Schedule (with LIVE formulas) ----------
    const scheduleSheet = workbook.addWorksheet('Amortization Schedule', { properties: { tabColor: { argb: '10B981' } } });

    scheduleSheet.columns = [
        { header: 'Period', key: 'period', width: 12 },
        { header: 'Date', key: 'date', width: 15 },
        { header: 'Opening Liab', key: 'opening', width: 20 },
        { header: 'Payment', key: 'payment', width: 18 },
        { header: 'Interest Expense', key: 'interest', width: 22 },
        { header: 'Principal Repaid', key: 'principal', width: 20 },
        { header: 'Closing Liab', key: 'closing', width: 20 },
        { header: 'Opening ROU', key: 'openingRou', width: 20 },
        { header: 'Depreciation', key: 'depreciation', width: 20 },
        { header: 'Closing ROU', key: 'closingRou', width: 20 },
    ];

    // Style header row
    scheduleSheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: '0F172A' } };
    });

    const freqMap: Record<string, number> = {
        'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1
    };
    const periodsPerYear = opts.paymentFrequency ? freqMap[opts.paymentFrequency] || 12 : 12;
    const periodicRate = new Decimal(opts.discountRate).div(100).div(periodsPerYear);
    if (opts.schedule.length === 0) {
        const buffer = await workbook.xlsx.writeBuffer();
        return new Uint8Array(buffer);
    }

    const depreciationAmt = opts.initialROU / opts.schedule.length;

    // Row 2 is the first data row (row 1 is headers)
    opts.schedule.forEach((row, index) => {
        const excelRow = index + 2;

        scheduleSheet.addRow({
            period: row.period,
            date: row.date || '',
            opening: index === 0 ? opts.initialLiability : row.openingBalance,
            payment: row.payment,
            interest: row.interest, // We will override with a formula in Excel unless it's complex
            principal: null,
            closing: null,
            openingRou: index === 0 ? opts.initialROU : row.openingRou,
            depreciation: row.depreciation,
            closingRou: null,
        });

        // We embed standard formulas, BUT because of modifications, opening balances 
        // DO NOT neatly cascade (formula `F${excelRow - 1}`) over breakpoints, so we output explicit backend calc values for opening balances to assure audit integrity,
        // and link the rest of the row with explicit cell logic.

        scheduleSheet.getCell(`E${excelRow}`).value = { formula: `ROUND(C${excelRow}*${periodicRate.toNumber()},4)`, result: row.interest } as any;
        scheduleSheet.getCell(`F${excelRow}`).value = { formula: `D${excelRow}-E${excelRow}` } as any;
        scheduleSheet.getCell(`G${excelRow}`).value = { formula: `C${excelRow}-F${excelRow}`, result: row.closingBalance } as any;

        scheduleSheet.getCell(`J${excelRow}`).value = { formula: `H${excelRow}-I${excelRow}`, result: row.closingRou } as any;
    });

    ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'].forEach(col => {
        scheduleSheet.getColumn(col).numFmt = '#,##0.00';
    });

    // Generate buffer
    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}

export interface PortfolioExportOptions {
    reportingDate: string; // ISO string
    leases: Array<ExcelExportOptions & { commencementDate?: string, id?: string }>;
}

export async function generatePortfolioExcel(opts: PortfolioExportOptions): Promise<Uint8Array> {
    if (opts.leases.length > 200) {
        throw new Error(`Portfolio export supports at most 200 leases. Received ${opts.leases.length}.`);
    }
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Lease Portfolio Engine';
    workbook.created = new Date();

    const reportingDate = new Date(opts.reportingDate);

    // ---------- Sheet 1: Lead Sheet ----------
    const leadSheet = workbook.addWorksheet('Lead Sheet', { properties: { tabColor: { argb: '4F46E5' } } });

    // Header
    leadSheet.columns = [
        { header: 'Lease ID', key: 'id', width: 25 },
        { header: 'Contract Title', key: 'title', width: 30 },
        { header: 'Commencement Date', key: 'commencement', width: 20 },
        { header: 'Discount Rate', key: 'rate', width: 15 },
        { header: 'Term (Months)', key: 'term', width: 15 },
        { header: 'Reporting Date', key: 'reportingDate', width: 20 },
        { header: 'ROU Asset (Reporting Date)', key: 'rou', width: 30 },
        { header: 'Lease Liability (Reporting Date)', key: 'liab', width: 30 },
        { header: 'Link to Details', key: 'link', width: 25 },
    ];

    leadSheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: '0F172A' } };
    });

    // ---------- Individual Lease Sheets ----------
    opts.leases.forEach((lease, lIndex) => {
        // Tab names must be <= 31 chars and unique
        let safeTabName = `${lease.id || 'Lease'} - ${lease.title}`.replace(/[\*\?\/\\\[\]]/g, '');
        if (safeTabName.length > 30) safeTabName = safeTabName.substring(0, 30);
        let tabName = safeTabName;
        let suffix = 1;
        while (workbook.getWorksheet(tabName)) {
            tabName = `${safeTabName.substring(0, 26)} (${suffix})`;
            suffix++;
        }

        const scheduleSheet = workbook.addWorksheet(tabName, { properties: { tabColor: { argb: '10B981' } } });

        scheduleSheet.columns = [
            { header: 'Period', key: 'period', width: 12 },
            { header: 'Date', key: 'date', width: 15 },
            { header: 'Opening Liab', key: 'opening', width: 22 },
            { header: 'Payment', key: 'payment', width: 18 },
            { header: 'Interest Expense', key: 'interest', width: 22 },
            { header: 'Principal Repaid', key: 'principal', width: 22 },
            { header: 'Closing Liab', key: 'closing', width: 22 },
            { header: 'Opening ROU', key: 'openingRou', width: 22 },
            { header: 'Depreciation', key: 'depreciation', width: 22 },
            { header: 'Closing ROU', key: 'closingRou', width: 22 },
        ];

        scheduleSheet.getRow(1).eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: '0F172A' } };
        });

        const freqMap: Record<string, number> = {
            'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1
        };
        const periodsPerYear = lease.paymentFrequency ? freqMap[lease.paymentFrequency] || 12 : 12;
        const periodicRate = new Decimal(lease.discountRate).div(100).div(periodsPerYear);
        const depreciationAmt = lease.schedule.length > 0 ? lease.initialROU / lease.schedule.length : 0;

        // Fill individual schedule
        lease.schedule.forEach((row, index) => {
            const excelRow = index + 2;

            if (index === 0) {
                scheduleSheet.addRow({
                    period: row.period,
                    date: row.date || '',
                    opening: lease.initialLiability,
                    payment: lease.monthlyPayment,
                    interest: null,
                    principal: null,
                    closing: null,
                    openingRou: lease.initialROU,
                    depreciation: row.depreciation ?? depreciationAmt,
                    closingRou: null,
                });
                scheduleSheet.getCell(`E${excelRow}`).value = { formula: `ROUND(C${excelRow}*${periodicRate.toNumber()},4)` } as any;
                scheduleSheet.getCell(`F${excelRow}`).value = { formula: `D${excelRow}-E${excelRow}` } as any;
                scheduleSheet.getCell(`G${excelRow}`).value = { formula: `C${excelRow}-F${excelRow}` } as any;
                scheduleSheet.getCell(`J${excelRow}`).value = { formula: `H${excelRow}-I${excelRow}` } as any;
            } else {
                scheduleSheet.addRow({
                    period: row.period,
                    date: row.date || '',
                    opening: null,
                    payment: lease.monthlyPayment,
                    interest: null,
                    principal: null,
                    closing: null,
                    openingRou: null,
                    depreciation: row.depreciation ?? depreciationAmt,
                    closingRou: null,
                });
                scheduleSheet.getCell(`C${excelRow}`).value = { formula: `G${excelRow - 1}` } as any;
                scheduleSheet.getCell(`E${excelRow}`).value = { formula: `ROUND(C${excelRow}*${periodicRate.toNumber()},4)` } as any;
                scheduleSheet.getCell(`F${excelRow}`).value = { formula: `D${excelRow}-E${excelRow}` } as any;
                scheduleSheet.getCell(`G${excelRow}`).value = { formula: `C${excelRow}-F${excelRow}` } as any;
                scheduleSheet.getCell(`H${excelRow}`).value = { formula: `J${excelRow - 1}` } as any;
                scheduleSheet.getCell(`J${excelRow}`).value = { formula: `H${excelRow}-I${excelRow}` } as any;
            }
        });

        // Add back-link to lead sheet
        scheduleSheet.addRow([]); // empty row
        const linkRow = scheduleSheet.addRow(['Back to Lead Sheet']);
        const linkCell = scheduleSheet.getCell(`A${linkRow.number}`);
        linkCell.value = { text: 'Back to Lead Sheet', hyperlink: `#'Lead Sheet'!A1` };
        linkCell.font = { color: { argb: '2563EB' }, underline: true };

        // Determine Reporting Date match
        let reportingPeriod = 1;
        if (lease.commencementDate) {
            const commDate = new Date(lease.commencementDate);
            const monthsPassed = (reportingDate.getFullYear() - commDate.getFullYear()) * 12 + (reportingDate.getMonth() - commDate.getMonth());
            if (monthsPassed > 0 && monthsPassed <= lease.termMonths) {
                reportingPeriod = monthsPassed;
            } else if (monthsPassed > lease.termMonths) {
                reportingPeriod = lease.termMonths;
            }
        }

        const rowData = lease.schedule[reportingPeriod - 1] || lease.schedule[0];

        ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'].forEach(col => scheduleSheet.getColumn(col).numFmt = '#,##0.00');

        // Add to lead sheet
        const leadRowObj = {
            id: lease.id || `LSE-${(lIndex + 1).toString().padStart(3, '0')}`,
            title: lease.title,
            commencement: lease.commencementDate ? new Date(lease.commencementDate).toISOString().split('T')[0] : 'N/A',
            rate: `${lease.discountRate}%`,
            term: lease.termMonths,
            reportingDate: reportingDate.toISOString().split('T')[0],
            rou: rowData.closingRou ?? rowData.closingBalance,
            liab: rowData.closingBalance,
            link: `Go to Working`
        };

        const lr = leadSheet.addRow(leadRowObj);

        // Link cell
        const linkLeadCell = leadSheet.getCell(`I${lr.number}`);
        linkLeadCell.value = { text: 'Go to Working', hyperlink: `#'${tabName}'!A1` };
        linkLeadCell.font = { color: { argb: '2563EB' }, underline: true };
    });

    ['G', 'H'].forEach(col => leadSheet.getColumn(col).numFmt = '#,##0.00');

    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}
