import ExcelJS from 'exceljs';
import Decimal from 'decimal.js';
import { computePeriodicRate, FREQ_MAP, computeElapsedPeriods, formatDdMmYyyy } from '../helpers';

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
    isModificationPoint?: boolean;
}

export interface ModificationHistoryEntry {
    effectiveDate?: string;
    effectivePeriod: number;
    previousLiability: number;
    newLiability: number;
    rouAdjustment: number;
    previousIBR: number;
    newIBR: number;
    gainLoss?: number;
    reason?: string;
}

export interface ExcelExportOptions {
    title: string;
    termMonths: number;
    monthlyPayment: number;
    discountRate: number;
    initialLiability: number;
    initialROU: number;
    schedule: ScheduleRow[];
    paymentFrequency?: string;
    paymentTiming?: string;
    ibrType?: string;
    initialDirectCosts?: number;
    leaseIncentives?: number;
    restorationCosts?: number;
    securityDeposit?: number;
    prepaidRent?: number;
    prepaidLeasePayments?: number;
    status?: string;
    modificationHistory?: ModificationHistoryEntry[];
}

/**
 * Neutralizes CSV/Excel formula injection (=, +, -, @, tab, CR) on untrusted strings.
 */
function sanitizeExcelText(value: string): string {
    if (!value) return '';
    if (/^[=+\-@\t\r]/.test(value)) {
        return `'${value}`;
    }
    return value;
}

/**
 * Builds the exact Excel interest formula matching the engine's effective interest basis.
 */
function buildInterestFormula(
    excelRow: number,
    periodicRateNum: number,
    paymentTiming: string,
    openingCol = 'C',
    paymentCol = 'D'
): string {
    if (paymentTiming === 'BEGINNING') {
        return `ROUND(MAX(0,${openingCol}${excelRow}-${paymentCol}${excelRow})*${periodicRateNum},4)`;
    }
    if (paymentTiming === 'MID') {
        const halfRate = new Decimal(1).plus(periodicRateNum).sqrt().minus(1).toNumber();
        return `ROUND(${openingCol}${excelRow}*${halfRate}+MAX(0,${openingCol}${excelRow}*(1+${halfRate})-${paymentCol}${excelRow})*${halfRate},4)`;
    }
    return `ROUND(${openingCol}${excelRow}*${periodicRateNum},4)`;
}

const CLEAN_PAGE_SETUP = {
    paperSize: 9 as const, // A4
    orientation: 'portrait' as const,
    horizontalDpi: 300,
    verticalDpi: 300,
};

function safeNum(v: unknown): number {
    const n = Number(v);
    return Number.isFinite(n) ? n : 0;
}

export async function generateLeaseExcel(opts: ExcelExportOptions): Promise<Uint8Array> {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Ind AS 116 / IFRS 16 Engine';
    workbook.created = new Date();

    const safeTitle = sanitizeExcelText(opts.title);
    const paymentFrequency = opts.paymentFrequency || 'MONTHLY';
    const paymentTiming = opts.paymentTiming || 'END';
    const ibrType = opts.ibrType || 'ANNUALISED';
    const periodsPerYear = FREQ_MAP[paymentFrequency] || 12;
    const periodicRate = computePeriodicRate(opts.discountRate, periodsPerYear, ibrType);

    // ---------- Sheet 1: Summary ----------
    const summarySheet = workbook.addWorksheet('Summary', {
        properties: { tabColor: { argb: 'FF4F46E5' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });

    summarySheet.columns = [
        { header: 'Parameter', key: 'param', width: 38 },
        { header: 'Value', key: 'value', width: 28 },
    ];

    const summaryData = [
        { param: 'Contract Title', value: safeTitle }, // B2
        { param: 'Lease Term (Months)', value: opts.termMonths }, // B3
        { param: 'Scheduled Periods', value: opts.schedule.length }, // B4
        { param: 'Base Periodic Payment', value: opts.monthlyPayment }, // B5
        { param: 'Payment Frequency', value: paymentFrequency }, // B6
        { param: 'Payment Timing', value: paymentTiming }, // B7
        { param: 'Discount Rate (IBR)', value: `${opts.discountRate}% (${ibrType})` }, // B8
        { param: 'Effective Periodic Rate', value: periodicRate.toNumber() }, // B9
        { param: 'Initial Direct Costs', value: opts.initialDirectCosts || 0 }, // B10
        { param: 'Lease Incentives', value: opts.leaseIncentives || 0 }, // B11
        { param: 'Restoration Costs (PV)', value: opts.restorationCosts || 0 }, // B12
        { param: 'Security Deposit (Gross)', value: opts.securityDeposit || 0 }, // B13
        { param: 'Prepaid Rent (Deposit + Upfront)', value: (opts.prepaidRent || 0) + (opts.prepaidLeasePayments || 0) }, // B14
        { param: 'Initial Lease Liability', value: opts.initialLiability }, // B15
        { param: 'Initial ROU Asset', value: { formula: 'B15+B10+B12-B11+B14', result: opts.initialROU } as any }, // B16
    ];

    summaryData.forEach(row => summarySheet.addRow(row));
    summarySheet.getCell('B9').numFmt = '0.000000%';
    ['B5', 'B10', 'B11', 'B12', 'B13', 'B14', 'B15', 'B16'].forEach(ref => {
        summarySheet.getCell(ref).numFmt = '#,##0.00';
    });

    const mods = opts.modificationHistory || [];
    const hasMods = mods.length > 0;
    const modByPeriod = new Map<number, ModificationHistoryEntry>();
    for (const m of mods) {
        if (m && typeof m.effectivePeriod === 'number') {
            modByPeriod.set(m.effectivePeriod, m);
        }
    }
    const firstModPeriod = mods.length > 0
        ? Math.min(...mods.map(m => Number(m.effectivePeriod) || 999999))
        : null;

    summarySheet.addRow({});
    if (hasMods) {
        const bannerRow = summarySheet.addRow({
            param: 'AMENDMENT STATUS',
            value: `MODIFIED (${mods.length} amendment${mods.length > 1 ? 's' : ''} — see highlighted amber rows in Schedule & "Amendments & Changes" sheet)`,
        });
        bannerRow.eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FF92400E' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEF3C7' } };
        });
        summarySheet.addRow({});
    }
    summarySheet.addRow({ param: '--- Auditor Formula Trace (Ind AS 116 / IFRS 16) ---', value: '' });
    summarySheet.addRow({ param: 'Effective Periodic Rate =', value: '(1 + Annual IBR)^(1 / PeriodsPerYear) - 1  [IFRS 16.B14]' });
    summarySheet.addRow({ param: 'Right-of-Use (ROU) Asset =', value: 'Initial Lease Liability + Direct Costs + Restoration PV - Incentives + Prepaid Rent [Para 24]' });

    const traceStart = summaryData.length + (hasMods ? 5 : 3);
    summarySheet.getRow(traceStart).font = { bold: true };
    summarySheet.getRow(traceStart + 1).font = { italic: true };
    summarySheet.getRow(traceStart + 2).font = { italic: true };

    summarySheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });

    // Detect whether the schedule contains any amendment/balance remeasurement
    let hasAnyScheduleMod = hasMods;
    if (!hasAnyScheduleMod) {
        for (let i = 1; i < opts.schedule.length; i++) {
            const p = opts.schedule[i - 1];
            const cur = opts.schedule[i];
            if (
                cur.isModificationPoint === true ||
                Math.abs(safeNum(cur.openingBalance) - safeNum(p.closingBalance)) > 0.5 ||
                Math.abs(safeNum(cur.openingRou) - safeNum(p.closingRou)) > 0.5
            ) {
                hasAnyScheduleMod = true;
                break;
            }
        }
    }

    // ---------- Sheet 2: Amortization Schedule (Pure Columns + Dedicated Remeasurement Columns) ----------
    const scheduleSheet = workbook.addWorksheet('Amortization Schedule', {
        properties: { tabColor: { argb: 'FF10B981' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });

    if (hasAnyScheduleMod) {
        scheduleSheet.columns = [
            { header: 'Period', key: 'period', width: 10 },
            { header: 'Date', key: 'date', width: 14 },
            { header: 'Opening Liab', key: 'opening', width: 18 },
            { header: 'Liab Remeas. (+/-)', key: 'liabRemeas', width: 18 },
            { header: 'Revised Liab', key: 'revisedLiab', width: 18 },
            { header: 'Payment', key: 'payment', width: 16 },
            { header: 'Interest Expense', key: 'interest', width: 18 },
            { header: 'Principal Repaid', key: 'principal', width: 18 },
            { header: 'Closing Liab', key: 'closing', width: 18 },
            { header: 'Opening ROU', key: 'openingRou', width: 18 },
            { header: 'ROU Remeas. (+/-)', key: 'rouRemeas', width: 18 },
            { header: 'Depreciation', key: 'depreciation', width: 18 },
            { header: 'Closing ROU', key: 'closingRou', width: 18 },
            { header: 'Schedule Status / Change Note', key: 'note', width: 46 },
        ];
    } else {
        scheduleSheet.columns = [
            { header: 'Period', key: 'period', width: 10 },
            { header: 'Date', key: 'date', width: 14 },
            { header: 'Opening Liab', key: 'opening', width: 18 },
            { header: 'Payment', key: 'payment', width: 16 },
            { header: 'Interest Expense', key: 'interest', width: 18 },
            { header: 'Principal Repaid', key: 'principal', width: 18 },
            { header: 'Closing Liab', key: 'closing', width: 18 },
            { header: 'Opening ROU', key: 'openingRou', width: 18 },
            { header: 'Depreciation', key: 'depreciation', width: 18 },
            { header: 'Closing ROU', key: 'closingRou', width: 18 },
            { header: 'Schedule Status / Change Note', key: 'note', width: 46 },
        ];
    }

    scheduleSheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });

    if (opts.schedule.length === 0) {
        const buffer = await workbook.xlsx.writeBuffer();
        return new Uint8Array(buffer);
    }

    const rateNum = periodicRate.toNumber();

    let seenMod = false;
    opts.schedule.forEach((row, index) => {
        const revisedOpeningLiab = safeNum(row.openingBalance);
        const revisedOpeningRou = safeNum(row.openingRou);
        const prevRow = index > 0 ? opts.schedule[index - 1] : null;
        const prevClosingLiab = prevRow ? safeNum(prevRow.closingBalance) : revisedOpeningLiab;
        const prevClosingRou = prevRow ? safeNum(prevRow.closingRou) : revisedOpeningRou;

        const modEntry = modByPeriod.get(row.period);
        const liabJump = index > 0 ? (revisedOpeningLiab - prevClosingLiab) : 0;
        const rouJump = index > 0 ? (revisedOpeningRou - prevClosingRou) : 0;
        const isModRow =
            Boolean(modEntry) ||
            row.isModificationPoint === true ||
            (index > 0 && (Math.abs(liabJump) > 0.5 || Math.abs(rouJump) > 0.5));
        const isHistoricalFrozen = firstModPeriod !== null && row.period < firstModPeriod;

        const liabAdj = isModRow
            ? (modEntry ? safeNum(modEntry.newLiability - modEntry.previousLiability) : liabJump)
            : 0;
        const rouAdj = isModRow
            ? (modEntry ? safeNum(modEntry.rouAdjustment) : rouJump)
            : 0;

        if (isModRow) seenMod = true;
        const isPostMod = seenMod && !isModRow;

        let changeNote = 'Original Schedule';
        if (isModRow) {
            const reasonTxt = modEntry?.reason ? sanitizeExcelText(modEntry.reason) : 'Lease Amended & Remeasured';
            changeNote = `AMENDED PERIOD (P${row.period}) — ${reasonTxt}`;
        } else if (isHistoricalFrozen) {
            changeNote = 'Historical (Frozen before amendment)';
        } else if (isPostMod) {
            changeNote = 'Revised Schedule (Post-amendment)';
        }

        const isLastRow = index === opts.schedule.length - 1;

        if (hasAnyScheduleMod) {
            const carryLiab = isModRow ? prevClosingLiab : revisedOpeningLiab;
            const carryRou = isModRow ? prevClosingRou : revisedOpeningRou;
            const addedRow = scheduleSheet.addRow({
                period: safeNum(row.period),
                date: row.date ? formatDdMmYyyy(row.date) : '',
                opening: carryLiab,
                liabRemeas: liabAdj,
                revisedLiab: null,
                payment: safeNum(row.payment),
                interest: safeNum(row.interest),
                principal: null,
                closing: null,
                openingRou: carryRou,
                rouRemeas: rouAdj,
                depreciation: safeNum(row.depreciation),
                closingRou: null,
                note: changeNote,
            });
            const r = addedRow.number;

            // E = C + D (Opening Liab + Liab Remeasurement = Revised Liab)
            scheduleSheet.getCell(`E${r}`).value = {
                formula: `C${r}+D${r}`,
                result: revisedOpeningLiab,
            } as any;

            // G = Interest (exact on historical frozen / final true-up, live formula on revised periods)
            if (isLastRow || isHistoricalFrozen) {
                scheduleSheet.getCell(`G${r}`).value = safeNum(row.interest);
            } else {
                scheduleSheet.getCell(`G${r}`).value = {
                    formula: buildInterestFormula(r, rateNum, paymentTiming, 'E', 'F'),
                    result: safeNum(row.interest),
                } as any;
            }
            // H = F - G (Payment - Interest = Principal)
            scheduleSheet.getCell(`H${r}`).value = {
                formula: `F${r}-G${r}`,
                result: safeNum(new Decimal(safeNum(row.payment)).minus(safeNum(row.interest)).toNumber()),
            } as any;
            // I = E - H (Revised Liab - Principal = Closing Liab)
            scheduleSheet.getCell(`I${r}`).value = {
                formula: `E${r}-H${r}`,
                result: safeNum(row.closingBalance),
            } as any;
            // M = J + K - L (Opening ROU + ROU Remeas - Depreciation = Closing ROU)
            scheduleSheet.getCell(`M${r}`).value = {
                formula: `J${r}+K${r}-L${r}`,
                result: safeNum(row.closingRou),
            } as any;

            if (isModRow) {
                addedRow.eachCell(cell => {
                    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEF3C7' } };
                    cell.font = { bold: true, color: { argb: 'FF92400E' } };
                });
            } else if (isPostMod) {
                addedRow.eachCell(cell => {
                    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFEFF6FF' } };
                });
            }
        } else {
            const addedRow = scheduleSheet.addRow({
                period: safeNum(row.period),
                date: row.date ? formatDdMmYyyy(row.date) : '',
                opening: revisedOpeningLiab,
                payment: safeNum(row.payment),
                interest: safeNum(row.interest),
                principal: null,
                closing: null,
                openingRou: revisedOpeningRou,
                depreciation: safeNum(row.depreciation),
                closingRou: null,
                note: changeNote,
            });
            const excelRow = addedRow.number;

            if (isLastRow) {
                scheduleSheet.getCell(`E${excelRow}`).value = safeNum(row.interest);
            } else {
                scheduleSheet.getCell(`E${excelRow}`).value = {
                    formula: buildInterestFormula(excelRow, rateNum, paymentTiming),
                    result: safeNum(row.interest),
                } as any;
            }
            scheduleSheet.getCell(`F${excelRow}`).value = {
                formula: `D${excelRow}-E${excelRow}`,
                result: safeNum(new Decimal(safeNum(row.payment)).minus(safeNum(row.interest)).toNumber()),
            } as any;
            scheduleSheet.getCell(`G${excelRow}`).value = {
                formula: `C${excelRow}-F${excelRow}`,
                result: safeNum(row.closingBalance),
            } as any;
            scheduleSheet.getCell(`J${excelRow}`).value = {
                formula: `H${excelRow}-I${excelRow}`,
                result: safeNum(row.closingRou),
            } as any;
        }
    });

    const numCols = hasAnyScheduleMod
        ? ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M']
        : ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'];
    numCols.forEach(col => {
        scheduleSheet.getColumn(col).numFmt = '#,##0.00';
    });

    // ---------- Sheet 3: Amendments & Changes (Before vs After Audit Sheet) ----------
    if (hasMods) {
        const modSheet = workbook.addWorksheet('Amendments and Changes', {
            properties: { tabColor: { argb: 'FFF59E0B' } },
            pageSetup: CLEAN_PAGE_SETUP,
        });
        modSheet.columns = [
            { header: 'Event #', key: 'num', width: 10 },
            { header: 'Effective Date', key: 'date', width: 16 },
            { header: 'Effective Period', key: 'period', width: 16 },
            { header: 'What Changed (Plain English)', key: 'reason', width: 42 },
            { header: 'Liability Before', key: 'prevLiab', width: 18 },
            { header: 'Liability After', key: 'newLiab', width: 18 },
            { header: 'Liability Change', key: 'deltaLiab', width: 18 },
            { header: 'ROU Adjustment', key: 'rouAdj', width: 18 },
            { header: 'IBR Before (%)', key: 'prevIbr', width: 14 },
            { header: 'IBR After (%)', key: 'newIbr', width: 14 },
            { header: 'P&L Gain / (Loss)', key: 'gainLoss', width: 18 },
        ];
        modSheet.getRow(1).eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF92400E' } };
        });

        mods.forEach((m, idx) => {
            const prevL = safeNum(m.previousLiability);
            const newL = safeNum(m.newLiability);
            const rouAdj = safeNum(m.rouAdjustment);
            const gl = safeNum(m.gainLoss);
            const row = modSheet.addRow({
                num: idx + 1,
                date: m.effectiveDate ? formatDdMmYyyy(m.effectiveDate) : '',
                period: safeNum(m.effectivePeriod),
                reason: sanitizeExcelText(m.reason || 'Lease Amendment'),
                prevLiab: prevL,
                newLiab: newL,
                deltaLiab: newL - prevL,
                rouAdj,
                prevIbr: safeNum(m.previousIBR),
                newIbr: safeNum(m.newIBR),
                gainLoss: gl,
            });
            row.eachCell(cell => {
                cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFFFBEB' } };
            });
        });

        ['E', 'F', 'G', 'H', 'K'].forEach(col => {
            modSheet.getColumn(col).numFmt = '#,##0.00';
        });

        modSheet.addRow({});
        const jeHeading = modSheet.addRow({
            num: 'JE',
            date: 'Account',
            period: 'Debit (Dr)',
            reason: 'Credit (Cr)',
        });
        jeHeading.eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
        });

        mods.forEach((m, idx) => {
            const deltaL = (Number(m.newLiability) || 0) - (Number(m.previousLiability) || 0);
            const rouAdj = Number(m.rouAdjustment) || 0;
            const gl = Number(m.gainLoss) || 0;
            if (rouAdj !== 0) {
                modSheet.addRow({
                    num: `#${idx + 1}`,
                    date: 'Right-of-Use (ROU) Asset',
                    period: rouAdj > 0 ? rouAdj : 0,
                    reason: rouAdj < 0 ? Math.abs(rouAdj) : 0,
                });
            }
            if (deltaL !== 0) {
                modSheet.addRow({
                    num: `#${idx + 1}`,
                    date: 'Lease Liability',
                    period: deltaL < 0 ? Math.abs(deltaL) : 0,
                    reason: deltaL > 0 ? deltaL : 0,
                });
            }
            if (gl !== 0) {
                modSheet.addRow({
                    num: `#${idx + 1}`,
                    date: gl > 0 ? 'Gain on Lease Modification (P&L)' : 'Loss on Lease Modification (P&L)',
                    period: gl < 0 ? Math.abs(gl) : 0,
                    reason: gl > 0 ? gl : 0,
                });
            }
        });
    }

    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}

export interface PortfolioExportOptions {
    reportingDate: string; // ISO string
    leases: Array<ExcelExportOptions & { commencementDate?: string; id?: string; status?: string }>;
}

export async function generatePortfolioExcel(opts: PortfolioExportOptions): Promise<Uint8Array> {
    if (opts.leases.length > 200) {
        throw new Error(`Portfolio export supports at most 200 leases. Received ${opts.leases.length}.`);
    }
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Ind AS 116 / IFRS 16 Portfolio Engine';
    workbook.created = new Date();

    const reportingDate = new Date(opts.reportingDate);
    const reportingDateIso = reportingDate.toISOString().split('T')[0];

    // ---------- Sheet 1: Lead Sheet ----------
    const leadSheet = workbook.addWorksheet('Lead Sheet', {
        properties: { tabColor: { argb: 'FF4F46E5' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });

    leadSheet.columns = [
        { header: 'Lease ID', key: 'id', width: 25 },
        { header: 'Contract Title', key: 'title', width: 30 },
        { header: 'Commencement Date', key: 'commencement', width: 20 },
        { header: 'Frequency', key: 'frequency', width: 14 },
        { header: 'Discount Rate', key: 'rate', width: 15 },
        { header: 'Term (Months)', key: 'term', width: 15 },
        { header: 'Reporting Date', key: 'reportingDate', width: 18 },
        { header: 'ROU Asset (Reporting Date)', key: 'rou', width: 28 },
        { header: 'Lease Liability (Reporting Date)', key: 'liab', width: 28 },
        { header: 'Link to Details', key: 'link', width: 22 },
    ];

    leadSheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });

    // ---------- Individual Lease Sheets ----------
    opts.leases.forEach((lease, lIndex) => {
        const safeTitle = sanitizeExcelText(lease.title || `Lease ${lIndex + 1}`);
        let safeTabName = `${lease.id || 'Lease'} - ${lease.title || lIndex + 1}`.replace(/[\*\?\/\\\[\]\:']/g, '').trim();
        if (!safeTabName) safeTabName = `Lease ${lIndex + 1}`;
        if (safeTabName.length > 30) safeTabName = safeTabName.substring(0, 30).trim();
        let tabName = safeTabName;
        let suffix = 1;
        while (workbook.getWorksheet(tabName)) {
            tabName = `${safeTabName.substring(0, 25)} (${suffix})`;
            suffix++;
        }

        const scheduleSheet = workbook.addWorksheet(tabName, {
            properties: { tabColor: { argb: 'FF10B981' } },
            pageSetup: CLEAN_PAGE_SETUP,
        });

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
            cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
        });

        const paymentFrequency = lease.paymentFrequency || 'MONTHLY';
        const paymentTiming = lease.paymentTiming || 'END';
        const ibrType = lease.ibrType || 'ANNUALISED';
        const periodsPerYear = FREQ_MAP[paymentFrequency] || 12;
        const periodicRate = computePeriodicRate(lease.discountRate, periodsPerYear, ibrType);
        const rateNum = periodicRate.toNumber();

        const scheduleRows = Array.isArray(lease.schedule) ? lease.schedule : [];

        scheduleRows.forEach((row, index) => {
            const excelRow = index + 2;
            const prevRow = index > 0 ? scheduleRows[index - 1] : null;
            const hasBreakpoint = prevRow != null && (
                Math.abs(row.openingBalance - prevRow.closingBalance) > 0.01 ||
                Math.abs((row.openingRou ?? 0) - (prevRow.closingRou ?? 0)) > 0.01
            );

            scheduleSheet.addRow({
                period: row.period,
                date: row.date ? formatDdMmYyyy(row.date) : '',
                opening: row.openingBalance,
                payment: row.payment, // Always use actual per-row payment (handles escalations & modifications)
                interest: row.interest,
                principal: null,
                closing: null,
                openingRou: row.openingRou ?? 0,
                depreciation: row.depreciation ?? 0,
                closingRou: null,
            });

            if (index > 0 && !hasBreakpoint) {
                scheduleSheet.getCell(`C${excelRow}`).value = { formula: `G${excelRow - 1}`, result: row.openingBalance } as any;
                scheduleSheet.getCell(`H${excelRow}`).value = { formula: `J${excelRow - 1}`, result: row.openingRou ?? 0 } as any;
            }

            const isLastRow = index === scheduleRows.length - 1;
            if (isLastRow || hasBreakpoint) {
                scheduleSheet.getCell(`E${excelRow}`).value = row.interest;
            } else {
                scheduleSheet.getCell(`E${excelRow}`).value = {
                    formula: buildInterestFormula(excelRow, rateNum, paymentTiming),
                    result: row.interest,
                } as any;
            }
            scheduleSheet.getCell(`F${excelRow}`).value = {
                formula: `D${excelRow}-E${excelRow}`,
                result: new Decimal(row.payment).minus(row.interest).toNumber(),
            } as any;
            scheduleSheet.getCell(`G${excelRow}`).value = {
                formula: `C${excelRow}-F${excelRow}`,
                result: row.closingBalance,
            } as any;
            scheduleSheet.getCell(`J${excelRow}`).value = {
                formula: `H${excelRow}-I${excelRow}`,
                result: row.closingRou ?? 0,
            } as any;
        });

        scheduleSheet.addRow([]);
        const linkRow = scheduleSheet.addRow(['Back to Lead Sheet']);
        const linkCell = scheduleSheet.getCell(`A${linkRow.number}`);
        linkCell.value = {
            formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
            result: 'Back to Lead Sheet',
        } as any;
        linkCell.font = { color: { argb: 'FF2563EB' }, underline: true };

        ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'].forEach(col => {
            scheduleSheet.getColumn(col).numFmt = '#,##0.00';
        });

        // Frequency-aware Reporting Date match (respecting pre-commencement leases = 0)
        let closingRou = 0;
        let closingLiab = 0;
        const commDate = lease.commencementDate ? new Date(lease.commencementDate) : null;

        if (scheduleRows.length > 0) {
            if (commDate && reportingDate < commDate) {
                // Ind AS 116.22: Not yet commenced — zero balance on BS
                closingRou = 0;
                closingLiab = 0;
            } else {
                // Match by period date if present, otherwise frequency-aware elapsed periods
                const matchingIdx = scheduleRows.reduce((best, r, idx) => {
                    if (r.date && new Date(r.date) <= reportingDate) return idx;
                    return best;
                }, -1);

                let rowData: ScheduleRow | undefined;
                if (matchingIdx >= 0) {
                    rowData = scheduleRows[matchingIdx];
                } else if (commDate) {
                    const elapsed = computeElapsedPeriods(commDate, reportingDate, periodsPerYear);
                    const idx = Math.min(Math.max(elapsed - 1, 0), scheduleRows.length - 1);
                    rowData = scheduleRows[idx];
                } else {
                    rowData = scheduleRows[0];
                }

                closingRou = rowData?.closingRou ?? 0;
                closingLiab = rowData?.closingBalance ?? 0;
            }
        }

        const lr = leadSheet.addRow({
            id: sanitizeExcelText(lease.id || `LSE-${(lIndex + 1).toString().padStart(3, '0')}`),
            title: safeTitle,
            commencement: commDate ? formatDdMmYyyy(commDate) : 'N/A',
            frequency: paymentFrequency,
            rate: `${lease.discountRate}%`,
            term: lease.termMonths,
            reportingDate: formatDdMmYyyy(reportingDateIso),
            rou: closingRou,
            liab: closingLiab,
            link: 'Go to Working',
        });

        const linkLeadCell = leadSheet.getCell(`J${lr.number}`);
        const escapedTab = tabName.replace(/'/g, "''");
        linkLeadCell.value = {
            formula: `HYPERLINK("#'${escapedTab}'!A1","Go to Working")`,
            result: 'Go to Working',
        } as any;
        linkLeadCell.font = { color: { argb: 'FF2563EB' }, underline: true };
    });

    ['H', 'I'].forEach(col => {
        leadSheet.getColumn(col).numFmt = '#,##0.00';
    });

    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}
