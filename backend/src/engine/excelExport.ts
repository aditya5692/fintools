import ExcelJS from 'exceljs';
import Decimal from 'decimal.js';
import {
    computePeriodicRate,
    FREQ_MAP,
    computeElapsedPeriods,
    formatDdMmYyyy,
    getPaymentTimingFraction,
    parseIsoDateUTC,
    formatIsoDateUTC,
} from '../helpers';
import { generateReportingSnapshot, LeaseForReporting } from './reporting';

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
    isTerminationRow?: boolean;
    exchangeDifference?: number;
    isExemptExpense?: boolean;
    straightLineExpense?: number;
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
    paymentDayOfMonth?: number;
    ibrType?: string;
    initialDirectCosts?: number;
    leaseIncentives?: number;
    restorationCosts?: number;
    securityDeposit?: number;
    prepaidRent?: number;
    prepaidLeasePayments?: number;
    commencementDatePayment?: number;
    status?: string;
    terminationDate?: string;
    terminationReason?: string;
    terminationGainLoss?: number;
    scope?: string;
    taxRate?: number;
    periodStartDate?: string; // ISO string or 'ALL'
    reportingDate?: string;   // ISO string
    isExempt?: boolean;
    exemptionType?: 'NONE' | 'SHORT_TERM' | 'LOW_VALUE';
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
 * Builds the exact Excel interest formula matching the engine's effective interest basis,
 * referencing a live Periodic Rate cell (rateRef) and supporting Advance Day-0, BEGINNING,
 * MID, CUSTOM day-of-month two-stage compounding, and END timings.
 */
function buildInterestFormula(
    excelRow: number,
    rateRef: string,
    paymentTiming: string,
    options: {
        openingCol?: string;
        paymentCol?: string;
        paymentDayOfMonth?: number;
        isAdvanceDay0?: boolean;
    } = {}
): string {
    const openingCol = options.openingCol ?? 'C';
    const paymentCol = options.paymentCol ?? 'D';
    if (options.isAdvanceDay0) {
        return `ROUND(${openingCol}${excelRow}*${rateRef},4)`;
    }
    if (paymentTiming === 'BEGINNING') {
        return `ROUND(MAX(0,${openingCol}${excelRow}-${paymentCol}${excelRow})*${rateRef},4)`;
    }
    const timingFraction = getPaymentTimingFraction(paymentTiming, options.paymentDayOfMonth);
    if (paymentTiming === 'MID' || (paymentTiming === 'CUSTOM' && timingFraction > 0 && timingFraction < 1)) {
        const f = Number(timingFraction.toFixed(10));
        const oneMinusF = Number((1 - timingFraction).toFixed(10));
        return `ROUND(${openingCol}${excelRow}*((1+${rateRef})^${f}-1)+(${openingCol}${excelRow}*(1+${rateRef})^${f}-${paymentCol}${excelRow})*((1+${rateRef})^${oneMinusF}-1),4)`;
    }
    return `ROUND(${openingCol}${excelRow}*${rateRef},4)`;
}

function detectAdvanceDay0Row(row: ScheduleRow | undefined, index: number, paymentTiming: string): boolean {
    if (!row || index !== 0 || paymentTiming !== 'BEGINNING') return false;
    return (
        safeNum(row.payment) > 0 &&
        Math.abs((safeNum(row.openingBalance) + safeNum(row.interest)) - safeNum(row.closingBalance)) < 0.5
    );
}

const CLEAN_PAGE_SETUP = {
    paperSize: 9 as const, // A4
    orientation: 'landscape' as const,
    fitToPage: true,
    fitToWidth: 1,
    fitToHeight: 0,
    horizontalDpi: 300,
    verticalDpi: 300,
};

const FONT_NAME = 'Calibri';
const THIN_GRID_BORDER: Partial<ExcelJS.Borders> = {
    top: { style: 'thin', color: { argb: 'FFCBD5E1' } },
    left: { style: 'thin', color: { argb: 'FFCBD5E1' } },
    bottom: { style: 'thin', color: { argb: 'FFCBD5E1' } },
    right: { style: 'thin', color: { argb: 'FFCBD5E1' } },
};
const DOUBLE_TOTAL_BORDER: Partial<ExcelJS.Borders> = {
    top: { style: 'thin', color: { argb: 'FF334155' } },
    left: { style: 'thin', color: { argb: 'FFCBD5E1' } },
    bottom: { style: 'double', color: { argb: 'FF0F172A' } },
    right: { style: 'thin', color: { argb: 'FFCBD5E1' } },
};

function applyTableBorders(
    ws: ExcelJS.Worksheet,
    startRow: number,
    endRow: number,
    startCol: number,
    endCol: number,
    totalRows: number[] = []
) {
    const totalSet = new Set(totalRows);
    for (let r = startRow; r <= endRow; r++) {
        const row = ws.getRow(r);
        const isTot = totalSet.has(r);
        for (let c = startCol; c <= endCol; c++) {
            row.getCell(c).border = isTot ? DOUBLE_TOTAL_BORDER : THIN_GRID_BORDER;
        }
    }
}

function applyWorkbookTypographyAndGridlines(
    workbook: ExcelJS.Workbook,
    freezeBySheetName: Map<string, number>
) {
    workbook.worksheets.forEach(ws => {
        const ySplit = freezeBySheetName.get(ws.name) ?? 1;
        ws.views = [{ state: 'frozen', ySplit, showGridLines: false }];
        ws.eachRow({ includeEmpty: false }, (row, rowNumber) => {
            if (!row.height) {
                if (rowNumber === 1) row.height = 22;
                else if (rowNumber === 2) row.height = 18;
                else if (rowNumber === ySplit) row.height = 26;
                else row.height = 19;
            }
            row.eachCell({ includeEmpty: false }, cell => {
                const existing = cell.font || {};
                cell.font = {
                    ...existing,
                    name: FONT_NAME,
                    size: existing.size ?? 10,
                };
                if (!cell.alignment) {
                    cell.alignment = { vertical: 'middle' };
                } else if (!cell.alignment.vertical) {
                    cell.alignment = { ...cell.alignment, vertical: 'middle' };
                }
            });
        });
    });
}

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

    const firstRowAdvanceDay0 = detectAdvanceDay0Row(opts.schedule[0], 0, paymentTiming);
    const inferredDay0Payment = opts.commencementDatePayment != null
        ? safeNum(opts.commencementDatePayment)
        : (firstRowAdvanceDay0 ? safeNum(opts.schedule[0]?.payment) : 0);
    const annualRateDec = safeNum(opts.discountRate) / 100;
    const periodicRateFormula = ibrType === 'PERIOD_SPECIFIC'
        ? 'B8'
        : `(1+B8)^(1/${periodsPerYear})-1`;

    const summaryData = [
        { param: 'Contract Title', value: safeTitle }, // B2
        { param: 'Lease Term (Months)', value: opts.termMonths }, // B3
        { param: 'Scheduled Periods', value: opts.schedule.length }, // B4
        { param: 'Base Periodic Payment', value: opts.monthlyPayment }, // B5
        { param: 'Payment Frequency', value: paymentFrequency }, // B6
        { param: 'Payment Timing', value: paymentTiming === 'CUSTOM' && opts.paymentDayOfMonth ? `CUSTOM (Day ${opts.paymentDayOfMonth})` : paymentTiming }, // B7
        { param: `Discount Rate (IBR — ${ibrType})`, value: annualRateDec }, // B8
        { param: 'Effective Periodic Rate', value: { formula: periodicRateFormula, result: periodicRate.toNumber() } as any }, // B9
        { param: 'Initial Direct Costs', value: opts.initialDirectCosts || 0 }, // B10
        { param: 'Lease Incentives', value: opts.leaseIncentives || 0 }, // B11
        { param: 'Restoration Costs (PV)', value: opts.restorationCosts || 0 }, // B12
        { param: 'Security Deposit (Gross)', value: opts.securityDeposit || 0 }, // B13
        { param: 'Prepaid Rent (Deposit + Upfront)', value: (opts.prepaidRent || 0) + (opts.prepaidLeasePayments || 0) }, // B14
        { param: 'Commencement Day-0 Advance Payment', value: inferredDay0Payment }, // B15
        { param: 'Initial Lease Liability', value: opts.initialLiability }, // B16
        { param: 'Initial ROU Asset', value: { formula: 'B16+B10+B12-B11+B14+B15', result: opts.initialROU } as any }, // B17
    ];

    summaryData.forEach(row => summarySheet.addRow(row));
    summarySheet.getCell('B8').numFmt = '0.00%';
    summarySheet.getCell('B9').numFmt = '0.000000%';
    ['B5', 'B10', 'B11', 'B12', 'B13', 'B14', 'B15', 'B16', 'B17'].forEach(ref => {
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

    const isSingleExempt =
        Boolean(opts.isExempt) ||
        (opts.schedule.length > 0 && Boolean(opts.schedule[0].isExemptExpense));

    // ---------- Sheet 2: Amortisation / Exempt Straight-Line Schedule ----------
    const scheduleSheet = workbook.addWorksheet('Amortisation Schedule', {
        properties: { tabColor: { argb: isSingleExempt ? 'FF7C3AED' : 'FF10B981' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });

    if (isSingleExempt) {
        const exLabel = opts.exemptionType === 'LOW_VALUE'
            ? 'Low-Value Asset Exemption (Ind AS 116.5(b))'
            : 'Short-Term Lease Exemption (Ind AS 116.5(a))';
        scheduleSheet.columns = [
            { header: 'Period', key: 'period', width: 10 },
            { header: 'Date', key: 'date', width: 14 },
            { header: 'Scheduled Cash Payment', key: 'payment', width: 22 },
            { header: 'Straight-Line Expense (P&L)', key: 'expense', width: 24 },
            { header: 'Periodic Prepaid / (Accrued)', key: 'diff', width: 24 },
            { header: 'Cumulative Prepaid / (Accrued)', key: 'cum', width: 26 },
            { header: 'Exemption Basis', key: 'basis', width: 42 },
        ];
        scheduleSheet.getRow(1).eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF4C1D95' } };
        });
        if (opts.schedule.length > 0) {
            const lastExRow = opts.schedule.length + 1;
            let runningCum = 0;
            const totalPayEx = opts.schedule.reduce((s, r) => s + safeNum(r.payment), 0);
            const slVal = Number((totalPayEx / opts.schedule.length).toFixed(4));
            opts.schedule.forEach((row, idx) => {
                const pay = safeNum(row.payment);
                const exp = row.straightLineExpense != null ? safeNum(row.straightLineExpense) : slVal;
                const diff = pay - exp;
                runningCum += diff;
                const added = scheduleSheet.addRow({
                    period: safeNum(row.period),
                    date: row.date ? formatDdMmYyyy(row.date) : '',
                    payment: pay,
                    expense: null,
                    diff: null,
                    cum: null,
                    basis: exLabel,
                });
                const r = added.number;
                scheduleSheet.getCell(`D${r}`).value = {
                    formula: `SUM($C$2:$C$${lastExRow})/COUNTA($A$2:$A$${lastExRow})`,
                    result: Number(exp.toFixed(2)),
                } as any;
                scheduleSheet.getCell(`E${r}`).value = { formula: `C${r}-D${r}`, result: Number(diff.toFixed(2)) } as any;
                scheduleSheet.getCell(`F${r}`).value = idx === 0
                    ? ({ formula: `E${r}`, result: Number(runningCum.toFixed(2)) } as any)
                    : ({ formula: `F${r - 1}+E${r}`, result: Number(runningCum.toFixed(2)) } as any);
            });
            ['C', 'D', 'E', 'F'].forEach(col => { scheduleSheet.getColumn(col).numFmt = '#,##0.00'; });
        }
        applyWorkbookTypographyAndGridlines(workbook, new Map());
        const buffer = await workbook.xlsx.writeBuffer();
        return new Uint8Array(buffer);
    }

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

    const summaryRateRef = 'Summary!$B$9';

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
        const isAdvanceDay0 = detectAdvanceDay0Row(row, index, paymentTiming);
        const isTermRow = row.isTerminationRow === true;
        if (isTermRow) {
            changeNote = `TERMINATED — Derecognised remaining Liability (${safeNum(row.openingBalance).toFixed(2)}) & ROU (${safeNum(row.openingRou).toFixed(2)})`;
        } else if (isAdvanceDay0 && changeNote === 'Original Schedule') {
            changeNote = 'Day-0 Advance Paid at Commencement (capitalized to ROU; excluded from Liability per Ind AS 116.26)';
        }
        const principalVal = isAdvanceDay0
            ? 0
            : (isTermRow
                ? safeNum(row.openingBalance)
                : Math.max(0, safeNum(new Decimal(safeNum(row.payment)).minus(safeNum(row.interest)).toNumber())));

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

            // Link Opening Liability & Opening ROU to prior row Closing (or Summary on row 2)
            if (index === 0) {
                scheduleSheet.getCell(`C${r}`).value = { formula: 'Summary!$B$16', result: carryLiab } as any;
                scheduleSheet.getCell(`J${r}`).value = { formula: 'Summary!$B$17', result: carryRou } as any;
            } else {
                scheduleSheet.getCell(`C${r}`).value = { formula: `I${r - 1}`, result: carryLiab } as any;
                scheduleSheet.getCell(`J${r}`).value = { formula: `M${r - 1}`, result: carryRou } as any;
            }

            // E = C + D (Opening Liab + Liab Remeasurement = Revised Liab)
            scheduleSheet.getCell(`E${r}`).value = {
                formula: `C${r}+D${r}`,
                result: revisedOpeningLiab,
            } as any;

            // G = Interest (exact on historical frozen / termination / final true-up, live formula on revised periods)
            if (isTermRow) {
                scheduleSheet.getCell(`G${r}`).value = 0;
            } else if (isLastRow || isHistoricalFrozen) {
                scheduleSheet.getCell(`G${r}`).value = safeNum(row.interest);
            } else {
                scheduleSheet.getCell(`G${r}`).value = {
                    formula: buildInterestFormula(r, summaryRateRef, paymentTiming, {
                        openingCol: 'E',
                        paymentCol: 'F',
                        paymentDayOfMonth: opts.paymentDayOfMonth,
                        isAdvanceDay0,
                    }),
                    result: safeNum(row.interest),
                } as any;
            }
            // H = Principal Repaid / Derecognised (always >= 0; 0 on Advance Day-0 & Rent-Free months)
            scheduleSheet.getCell(`H${r}`).value = isTermRow
                ? { formula: `E${r}`, result: revisedOpeningLiab } as any
                : (isAdvanceDay0
                    ? 0
                    : { formula: `MAX(0,F${r}-G${r})`, result: principalVal } as any);
            // I = Closing Liab (E + G - F normally; E + G on Day-0 Advance; 0 on Termination)
            scheduleSheet.getCell(`I${r}`).value = isTermRow
                ? 0
                : (isAdvanceDay0
                    ? { formula: `E${r}+G${r}`, result: safeNum(row.closingBalance) } as any
                    : { formula: `E${r}+G${r}-F${r}`, result: safeNum(row.closingBalance) } as any);
            // M = J + K - L (0.00 on termination derecognition)
            scheduleSheet.getCell(`M${r}`).value = isTermRow
                ? 0
                : ({
                    formula: `J${r}+K${r}-L${r}`,
                    result: safeNum(row.closingRou),
                } as any);

            if (isTermRow) {
                addedRow.eachCell(cell => {
                    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEE2E2' } };
                    cell.font = { bold: true, color: { argb: 'FF991B1B' } };
                });
            } else if (isModRow) {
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

            // Link Opening Liability & Opening ROU cleanly from Summary (P1) and prior Closing (P2..PN)
            if (index === 0) {
                scheduleSheet.getCell(`C${excelRow}`).value = { formula: 'Summary!$B$16', result: revisedOpeningLiab } as any;
                scheduleSheet.getCell(`H${excelRow}`).value = { formula: 'Summary!$B$17', result: revisedOpeningRou } as any;
            } else {
                scheduleSheet.getCell(`C${excelRow}`).value = { formula: `G${excelRow - 1}`, result: revisedOpeningLiab } as any;
                scheduleSheet.getCell(`H${excelRow}`).value = { formula: `J${excelRow - 1}`, result: revisedOpeningRou } as any;
            }

            if (isTermRow) {
                scheduleSheet.getCell(`E${excelRow}`).value = 0;
            } else if (isLastRow) {
                scheduleSheet.getCell(`E${excelRow}`).value = safeNum(row.interest);
            } else {
                scheduleSheet.getCell(`E${excelRow}`).value = {
                    formula: buildInterestFormula(excelRow, summaryRateRef, paymentTiming, {
                        openingCol: 'C',
                        paymentCol: 'D',
                        paymentDayOfMonth: opts.paymentDayOfMonth,
                        isAdvanceDay0,
                    }),
                    result: safeNum(row.interest),
                } as any;
            }
            scheduleSheet.getCell(`F${excelRow}`).value = isTermRow
                ? { formula: `C${excelRow}`, result: revisedOpeningLiab } as any
                : (isAdvanceDay0
                    ? 0
                    : { formula: `MAX(0,D${excelRow}-E${excelRow})`, result: principalVal } as any);
            scheduleSheet.getCell(`G${excelRow}`).value = isTermRow
                ? 0
                : (isAdvanceDay0
                    ? { formula: `C${excelRow}+E${excelRow}`, result: safeNum(row.closingBalance) } as any
                    : { formula: `C${excelRow}+E${excelRow}-D${excelRow}`, result: safeNum(row.closingBalance) } as any);
            scheduleSheet.getCell(`J${excelRow}`).value = isTermRow
                ? 0
                : ({
                    formula: `H${excelRow}-I${excelRow}`,
                    result: safeNum(row.closingRou),
                } as any);
            if (isTermRow) {
                addedRow.eachCell(cell => {
                    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEE2E2' } };
                    cell.font = { bold: true, color: { argb: 'FF991B1B' } };
                });
            }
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

    // ---------- Sheet 3B: Termination Impact (Single Lease, when terminated) ----------
    const singleTermIdx = opts.schedule.findIndex(r => r.isTerminationRow === true);
    if (singleTermIdx >= 0) {
        const tRow = opts.schedule[singleTermIdx];
        const tExcelRow = singleTermIdx + 2;
        const tLiabCol = hasAnyScheduleMod ? 'E' : 'C';
        const tRouCol = hasAnyScheduleMod ? 'J' : 'H';
        const tPenCol = hasAnyScheduleMod ? 'F' : 'D';
        const tLiab = safeNum(tRow.openingBalance);
        const tRou = safeNum(tRow.openingRou);
        const tPen = safeNum(tRow.payment);
        const tGL = opts.terminationGainLoss != null ? safeNum(opts.terminationGainLoss) : (tLiab - tRou - tPen);

        const termSheet = workbook.addWorksheet('Termination Impact', {
            properties: { tabColor: { argb: 'FFDC2626' } },
            pageSetup: CLEAN_PAGE_SETUP,
        });
        termSheet.columns = [
            { header: 'Ind AS 116.46(a) Termination Summary', key: 'item', width: 44 },
            { header: 'Amount (INR)', key: 'amount', width: 22 },
            { header: 'Source / Accounting Basis', key: 'ref', width: 42 },
        ];
        termSheet.getRow(1).eachCell(cell => {
            cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF991B1B' } };
        });

        termSheet.addRow({ item: 'Contract Title', amount: safeTitle, ref: 'Summary!B2' });
        termSheet.addRow({ item: 'Termination Date', amount: tRow.date ? formatDdMmYyyy(tRow.date) : (opts.terminationDate ? formatDdMmYyyy(opts.terminationDate) : ''), ref: `Amortisation Schedule Row ${tExcelRow}` });
        termSheet.addRow({ item: 'Termination Reason', amount: sanitizeExcelText(opts.terminationReason || 'Early Termination / Exit'), ref: 'Contract Event' });
        termSheet.addRow({});
        const rTLiab = termSheet.addRow({
            item: 'Carrying Lease Liability Derecognised',
            amount: { formula: `'Amortisation Schedule'!${tLiabCol}${tExcelRow}`, result: tLiab } as any,
            ref: `='Amortisation Schedule'!${tLiabCol}${tExcelRow}`,
        });
        const rTRou = termSheet.addRow({
            item: 'Carrying ROU Asset Derecognised',
            amount: { formula: `'Amortisation Schedule'!${tRouCol}${tExcelRow}`, result: tRou } as any,
            ref: `='Amortisation Schedule'!${tRouCol}${tExcelRow}`,
        });
        const rTPen = termSheet.addRow({
            item: 'Less: Early Termination Penalty / Settlement Paid',
            amount: { formula: `'Amortisation Schedule'!${tPenCol}${tExcelRow}`, result: tPen } as any,
            ref: `='Amortisation Schedule'!${tPenCol}${tExcelRow}`,
        });
        const rTGL = termSheet.addRow({
            item: tGL >= 0 ? 'Net Gain on Lease Termination (P&L)' : 'Net Loss on Lease Termination (P&L)',
            amount: { formula: `B${rTLiab.number}-B${rTRou.number}-B${rTPen.number}`, result: Number(tGL.toFixed(2)) } as any,
            ref: 'Ind AS 116.46(a): Liability − ROU − Penalty',
        });
        rTGL.eachCell(c => {
            c.font = { bold: true, color: { argb: tGL >= 0 ? 'FF065F46' : 'FF991B1B' } };
            c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: tGL >= 0 ? 'FFD1FAE5' : 'FFFEE2E2' } };
        });

        termSheet.addRow({});
        const jeHdr = termSheet.addRow({ item: 'Termination Journal Entry — Account', amount: 'Debit (INR)', ref: 'Credit (INR)' });
        jeHdr.eachCell(c => {
            c.font = { bold: true, color: { argb: 'FFFFFFFF' } };
            c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
        });
        const j1 = termSheet.addRow({ item: 'Lease Liability (Derecognition)', amount: { formula: `B${rTLiab.number}`, result: tLiab } as any, ref: 0 });
        const j2 = termSheet.addRow({ item: 'Right-of-Use (ROU) Asset (Derecognition)', amount: 0, ref: { formula: `B${rTRou.number}`, result: tRou } as any });
        let lastJeRow = j2.number;
        if (tPen > 0) {
            const jPen = termSheet.addRow({ item: 'Cash / Bank (Termination Penalty)', amount: 0, ref: { formula: `B${rTPen.number}`, result: tPen } as any });
            lastJeRow = jPen.number;
        }
        const jGL = termSheet.addRow({
            item: tGL >= 0 ? 'Gain on Lease Termination (P&L)' : 'Loss on Lease Termination (P&L)',
            amount: tGL < 0 ? ({ formula: `ABS(B${rTGL.number})`, result: Number(Math.abs(tGL).toFixed(2)) } as any) : 0,
            ref: tGL >= 0 ? ({ formula: `B${rTGL.number}`, result: Number(tGL.toFixed(2)) } as any) : 0,
        });
        lastJeRow = jGL.number;
        const jTot = termSheet.addRow({
            item: 'TOTAL (Balanced Check)',
            amount: { formula: `SUM(B${j1.number}:B${lastJeRow})`, result: Number((tLiab + (tGL < 0 ? Math.abs(tGL) : 0)).toFixed(2)) } as any,
            ref: { formula: `SUM(C${j1.number}:C${lastJeRow})`, result: Number((tRou + tPen + (tGL >= 0 ? tGL : 0)).toFixed(2)) } as any,
        });
        jTot.font = { bold: true };
        for (let rr = 6; rr <= termSheet.rowCount; rr++) {
            const bC = termSheet.getCell(`B${rr}`);
            const cC = termSheet.getCell(`C${rr}`);
            if (rr !== jeHdr.number) {
                if (typeof bC.value === 'number' || (bC.value && typeof bC.value === 'object')) bC.numFmt = '#,##0.00';
                if (rr >= j1.number && (typeof cC.value === 'number' || (cC.value && typeof cC.value === 'object'))) cC.numFmt = '#,##0.00';
            }
        }
    }

    // ---------- Sheet 4 (or 3): Formula-Linked Disclosures (Single Lease) ----------
    const singleDiscSheet = workbook.addWorksheet('Disclosures', {
        properties: { tabColor: { argb: 'FF6366F1' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    singleDiscSheet.columns = [
        { header: 'Ind AS 116 / Schedule III Line Item', key: 'item', width: 46 },
        { header: 'Amount (INR)', key: 'amount', width: 22 },
        { header: 'Standard / Source Link', key: 'ref', width: 38 },
    ];
    singleDiscSheet.getRow(1).eachCell(cell => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF312E81' } };
    });

    const lastSRow = opts.schedule.length + 1;
    const sIntCol = hasAnyScheduleMod ? 'G' : 'E';
    const sPrinCol = hasAnyScheduleMod ? 'H' : 'F';
    const sPayCol = hasAnyScheduleMod ? 'F' : 'D';
    const sDepCol = hasAnyScheduleMod ? 'L' : 'I';
    const sCloseLiabCol = hasAnyScheduleMod ? 'I' : 'G';
    const sCloseRouCol = hasAnyScheduleMod ? 'M' : 'J';
    const sOpenLiabCol = hasAnyScheduleMod ? 'E' : 'C';
    const sOpenRouCol = hasAnyScheduleMod ? 'J' : 'H';
    const singleTaxRate = (opts.taxRate ?? 25.0) / 100;

    // Resolve optional reporting window for period-filtered single-lease disclosures
    const hasCustomWindow = Boolean(opts.reportingDate);
    const repDateObj = opts.reportingDate ? parseIsoDateUTC(opts.reportingDate) : null;
    const repDateIso = repDateObj ? formatIsoDateUTC(repDateObj) : null;
    const isAllPeriodStart = !opts.periodStartDate || opts.periodStartDate === 'ALL';
    const startDateObj = !isAllPeriodStart && opts.periodStartDate ? parseIsoDateUTC(opts.periodStartDate) : null;
    const startDateIso = startDateObj ? formatIsoDateUTC(startDateObj) : null;

    // Determine exact schedule row indices inside the selected window (1-based Excel row = idx + 2)
    const periodIndices: number[] = [];
    let asOfIdx = opts.schedule.length - 1;
    if (hasCustomWindow && repDateObj) {
        asOfIdx = -1;
        opts.schedule.forEach((r, idx) => {
            if (!r.date) {
                periodIndices.push(idx);
                asOfIdx = idx;
                return;
            }
            const d = parseIsoDateUTC(r.date);
            if (d <= repDateObj) {
                asOfIdx = idx;
                if (!startDateObj || d >= startDateObj) {
                    periodIndices.push(idx);
                }
            }
        });
    } else {
        for (let i = 0; i < opts.schedule.length; i++) periodIndices.push(i);
    }

    const nonTermPeriodIndices = periodIndices.filter(i => !opts.schedule[i].isTerminationRow);
    const termInPeriod = singleTermIdx >= 0 && periodIndices.includes(singleTermIdx);

    const buildRangeFormula = (indices: number[], col: string): string | null => {
        if (indices.length === 0) return null;
        const firstR = indices[0] + 2;
        const lastR = indices[indices.length - 1] + 2;
        // Check contiguous
        let contiguous = true;
        for (let k = 1; k < indices.length; k++) {
            if (indices[k] !== indices[k - 1] + 1) {
                contiguous = false;
                break;
            }
        }
        if (contiguous) {
            return `SUM('Amortisation Schedule'!${col}${firstR}:${col}${lastR})`;
        }
        return indices.map(i => `'Amortisation Schedule'!${col}${i + 2}`).join('+');
    };

    const totalSInt = periodIndices.reduce((s, i) => s + safeNum(opts.schedule[i].interest), 0);
    const totalSDep = periodIndices.reduce((s, i) => s + safeNum(opts.schedule[i].depreciation), 0);
    const totalSPay = nonTermPeriodIndices.reduce((s, i) => s + safeNum(opts.schedule[i].payment), 0);
    const totalSPrin = nonTermPeriodIndices.reduce((s, i) => {
        const r = opts.schedule[i];
        const isAdv = detectAdvanceDay0Row(r, i, paymentTiming);
        if (isAdv) return s - safeNum(r.interest);
        return s + (safeNum(r.payment) - safeNum(r.interest));
    }, 0);
    const periodDay0Payment = periodIndices.includes(0) ? inferredDay0Payment : 0;

    const endLiabVal = asOfIdx >= 0 ? safeNum(opts.schedule[asOfIdx]?.closingBalance) : 0;
    const endRouVal = asOfIdx >= 0 ? safeNum(opts.schedule[asOfIdx]?.closingRou) : 0;
    const endExcelRow = asOfIdx >= 0 ? asOfIdx + 2 : null;
    const computedSingleTermGL = termInPeriod
        ? (safeNum(opts.schedule[singleTermIdx].openingBalance) - safeNum(opts.schedule[singleTermIdx].openingRou) - safeNum(opts.schedule[singleTermIdx].payment))
        : 0;
    const termGainLossVal = termInPeriod
        ? (opts.terminationGainLoss != null ? safeNum(opts.terminationGainLoss) : computedSingleTermGL)
        : 0;
    const termDerecLiabVal = termInPeriod ? safeNum(opts.schedule[singleTermIdx].openingBalance) : 0;
    const termDerecRouVal = termInPeriod ? safeNum(opts.schedule[singleTermIdx].openingRou) : 0;
    const termPenaltyVal = termInPeriod ? safeNum(opts.schedule[singleTermIdx].payment) : 0;

    const periodHeadingSuffix = hasCustomWindow
        ? (startDateIso ? `(${formatDdMmYyyy(startDateIso)} to ${formatDdMmYyyy(repDateIso!)})` : `(Inception to ${formatDdMmYyyy(repDateIso!)})`)
        : '(Full Lease Term)';
    const asOfHeadingSuffix = hasCustomWindow
        ? `(As of ${formatDdMmYyyy(repDateIso!)})`
        : '(Last Period)';

    singleDiscSheet.addRow({ item: 'Key Parameters (Linked to Summary)', amount: '', ref: 'Source' }).font = { bold: true };
    singleDiscSheet.addRow({ item: 'Contract Title', amount: safeTitle, ref: 'Summary!B2' });
    singleDiscSheet.addRow({
        item: 'Reporting Period Start',
        amount: startDateIso ? formatDdMmYyyy(startDateIso) : 'All Periods (Inception)',
        ref: 'User Selected Reporting Window',
    });
    singleDiscSheet.addRow({
        item: 'Reporting Date (As Of)',
        amount: repDateIso ? formatDdMmYyyy(repDateIso) : (opts.schedule[opts.schedule.length - 1]?.date ? formatDdMmYyyy(opts.schedule[opts.schedule.length - 1].date!) : 'End of Term'),
        ref: 'Ind AS 116 / Schedule III Cut-off Date',
    });
    const taxRateRowSingle = singleDiscSheet.addRow({ item: 'Applicable Corporate Tax Rate', amount: singleTaxRate, ref: 'Ind AS 12 Input' });
    taxRateRowSingle.getCell(2).numFmt = '0.00%';
    singleDiscSheet.addRow({});

    const intFormula = buildRangeFormula(periodIndices, sIntCol);
    const depFormula = buildRangeFormula(periodIndices, sDepCol);
    const payFormula = buildRangeFormula(nonTermPeriodIndices, sPayCol);
    const prinFormula = buildRangeFormula(nonTermPeriodIndices, sPrinCol);

    singleDiscSheet.addRow({ item: `Statement of Profit & Loss ${periodHeadingSuffix}`, amount: '', ref: 'Ind AS 116.53' }).font = { bold: true };
    singleDiscSheet.addRow({
        item: 'Interest Expense on Lease Liability',
        amount: intFormula ? ({ formula: intFormula, result: Number(totalSInt.toFixed(2)) } as any) : 0,
        ref: `Ind AS 116.53(b) — Amort. Schedule Col ${sIntCol}`,
    });
    singleDiscSheet.addRow({
        item: 'Depreciation Expense on ROU Asset',
        amount: depFormula ? ({ formula: depFormula, result: Number(totalSDep.toFixed(2)) } as any) : 0,
        ref: `Ind AS 116.53(a) — Amort. Schedule Col ${sDepCol}`,
    });
    singleDiscSheet.addRow({
        item: 'Gain / (Loss) on Lease Termination',
        amount: termInPeriod
            ? ({
                formula: `'Amortisation Schedule'!${sOpenLiabCol}${singleTermIdx + 2}-'Amortisation Schedule'!${sOpenRouCol}${singleTermIdx + 2}-'Amortisation Schedule'!${sPayCol}${singleTermIdx + 2}`,
                result: Number(termGainLossVal.toFixed(2)),
            } as any)
            : 0,
        ref: termInPeriod ? 'Linked to Amortisation Schedule Termination Row (Ind AS 116.46(a))' : 'Ind AS 116.46(a)',
    });
    if (termInPeriod) {
        singleDiscSheet.addRow({
            item: '   Lease Liability Derecognised on Termination',
            amount: { formula: `'Amortisation Schedule'!${sOpenLiabCol}${singleTermIdx + 2}`, result: Number(termDerecLiabVal.toFixed(2)) } as any,
            ref: `Amort. Schedule!${sOpenLiabCol}${singleTermIdx + 2}`,
        });
        singleDiscSheet.addRow({
            item: '   ROU Asset Derecognised on Termination',
            amount: { formula: `'Amortisation Schedule'!${sOpenRouCol}${singleTermIdx + 2}`, result: Number(termDerecRouVal.toFixed(2)) } as any,
            ref: `Amort. Schedule!${sOpenRouCol}${singleTermIdx + 2}`,
        });
        if (termPenaltyVal > 0) {
            singleDiscSheet.addRow({
                item: '   Termination Penalty Paid',
                amount: { formula: `'Amortisation Schedule'!${sPayCol}${singleTermIdx + 2}`, result: Number(termPenaltyVal.toFixed(2)) } as any,
                ref: `Amort. Schedule!${sPayCol}${singleTermIdx + 2}`,
            });
        }
    }
    singleDiscSheet.addRow({});
    singleDiscSheet.addRow({ item: `Statement of Cash Flows ${periodHeadingSuffix}`, amount: '', ref: 'Ind AS 116.53(g)' }).font = { bold: true };
    const sTotalPayRow = singleDiscSheet.addRow({
        item: 'Total Cash Outflow (Scheduled Payments)',
        amount: payFormula ? ({ formula: payFormula, result: Number(totalSPay.toFixed(2)) } as any) : 0,
        ref: `Amort. Schedule Col ${sPayCol}`,
    });
    const sDay0Row = singleDiscSheet.addRow({
        item: '   Less: Commencement Day-0 Advance (Capitalized to ROU)',
        amount: periodDay0Payment > 0 ? ({ formula: 'Summary!B15', result: periodDay0Payment } as any) : 0,
        ref: 'Summary!B15 (Ind AS 116.24(b) & 116.26)',
    });
    singleDiscSheet.addRow({
        item: '   Scheduled Liability Cash Outflow (Principal + Interest)',
        amount: { formula: `B${sTotalPayRow.number}-B${sDay0Row.number}`, result: Number((totalSPay - periodDay0Payment).toFixed(2)) } as any,
        ref: 'Ties to Principal + Interest in Selected Period',
    });
    singleDiscSheet.addRow({
        item: 'Principal Portion of Lease Payments',
        amount: prinFormula ? ({ formula: prinFormula, result: Number(totalSPrin.toFixed(2)) } as any) : 0,
        ref: `Amort. Schedule Col ${sPrinCol}`,
    });
    singleDiscSheet.addRow({});
    singleDiscSheet.addRow({ item: `Balance Sheet — Initial & Ending Carrying Amounts ${asOfHeadingSuffix}`, amount: '', ref: 'Ind AS 116.47' }).font = { bold: true };
    singleDiscSheet.addRow({
        item: 'Initial Lease Liability',
        amount: { formula: 'Summary!B16', result: safeNum(opts.initialLiability) } as any,
        ref: 'Summary!B16',
    });
    singleDiscSheet.addRow({
        item: 'Initial Right-of-Use (ROU) Asset',
        amount: { formula: 'Summary!B17', result: safeNum(opts.initialROU) } as any,
        ref: 'Summary!B17',
    });
    const endLiabRow = singleDiscSheet.addRow({
        item: `Ending Lease Liability ${asOfHeadingSuffix}`,
        amount: endExcelRow != null
            ? ({ formula: `'Amortisation Schedule'!${sCloseLiabCol}${endExcelRow}`, result: endLiabVal } as any)
            : 0,
        ref: endExcelRow != null ? `Amort. Schedule!${sCloseLiabCol}${endExcelRow}` : 'Pre-commencement (₹0.00)',
    });
    const endRouRow = singleDiscSheet.addRow({
        item: `Ending ROU Asset ${asOfHeadingSuffix}`,
        amount: endExcelRow != null
            ? ({ formula: `'Amortisation Schedule'!${sCloseRouCol}${endExcelRow}`, result: endRouVal } as any)
            : 0,
        ref: endExcelRow != null ? `Amort. Schedule!${sCloseRouCol}${endExcelRow}` : 'Pre-commencement (₹0.00)',
    });
    singleDiscSheet.addRow({});
    singleDiscSheet.addRow({ item: `Ind AS 12 Deferred Tax ${asOfHeadingSuffix}`, amount: '', ref: 'Ind AS 12 (2023 Amendment)' }).font = { bold: true };
    const sDtaRow = singleDiscSheet.addRow({
        item: 'Gross Deferred Tax Asset (Closing Liab × Tax Rate)',
        amount: { formula: `B${endLiabRow.number}*B${taxRateRowSingle.number}`, result: Number((endLiabVal * singleTaxRate).toFixed(2)) } as any,
        ref: 'Linked Formula',
    });
    const sDtlRow = singleDiscSheet.addRow({
        item: 'Gross Deferred Tax Liability (Closing ROU × Tax Rate)',
        amount: { formula: `B${endRouRow.number}*B${taxRateRowSingle.number}`, result: Number((endRouVal * singleTaxRate).toFixed(2)) } as any,
        ref: 'Linked Formula',
    });
    singleDiscSheet.addRow({
        item: 'Net Deferred Tax Asset / (Liability)',
        amount: { formula: `B${sDtaRow.number}-B${sDtlRow.number}`, result: Number(((endLiabVal - endRouVal) * singleTaxRate).toFixed(2)) } as any,
        ref: 'DTA − DTL',
    });
    for (let rr = 8; rr <= singleDiscSheet.rowCount; rr++) {
        const c = singleDiscSheet.getCell(`B${rr}`);
        if (c.value !== '' && c.value != null) {
            c.numFmt = '#,##0.00';
        }
    }

    // Freeze top header row, remove gridlines & apply uniform Calibri typography on all sheets
    applyWorkbookTypographyAndGridlines(workbook, new Map());

    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}

export interface PortfolioExportOptions {
    reportingDate: string; // ISO string
    periodStartDate?: string; // ISO string
    taxRate?: number; // e.g. 25.0
    companyName?: string;
    cinNumber?: string;
    leases: Array<ExcelExportOptions & {
        commencementDate?: string;
        endDate?: string;
        id?: string;
        status?: string;
        scope?: string;
        terminationDate?: string;
        terminationReason?: string;
        terminationGainLoss?: number;
        isExempt?: boolean;
        exemptionType?: 'NONE' | 'SHORT_TERM' | 'LOW_VALUE';
        variableLeaseExpenseForPeriod?: number;
        subleaseIncomeForPeriod?: number;
        impairmentForPeriod?: number;
        modificationAdjustmentForPeriod?: number;
    }>;
}

const ACCT_NUM_FMT = '_(* #,##0_);_(* (#,##0);_(* "-"??_);_(@_)';
const DISC_NUM_FMT = '_(* #,##0.00_);_(* (#,##0.00);_(* "-"??_);_(@_)';

export async function generatePortfolioExcel(opts: PortfolioExportOptions): Promise<Uint8Array> {
    if (opts.leases.length > 5000) {
        throw new Error(`Portfolio export supports at most 5,000 leases. Received ${opts.leases.length}.`);
    }
    // Match reporting.ts: exclude DRAFT leases from statutory reporting & workbook (unless all leases are DRAFT)
    const nonDraftLeases = opts.leases.filter(l => l.status !== 'DRAFT');
    const exportLeases = nonDraftLeases.length > 0 ? nonDraftLeases : opts.leases;
    opts = { ...opts, leases: exportLeases };

    // Enterprise Compact Mode (> 150 leases): avoids Excel sheet-count / memory walls by
    // generating Lead Sheet, Disclosures (Ind AS 116), and a unified All_Lease_Schedules sheet
    if (opts.leases.length > 150) {
        return generateCompactEnterprisePortfolioExcel(opts);
    }
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Ind AS 116 / IFRS 16 Portfolio Engine';
    workbook.created = new Date();

    const reportingDate = parseIsoDateUTC(opts.reportingDate);
    const reportingDateIso = formatIsoDateUTC(reportingDate);
    const companyTitle = (() => {
        const name = (opts.companyName || '').trim();
        const cin = (opts.cinNumber || '').trim();
        if (name && cin) return sanitizeExcelText(`${name} (CIN: ${cin})`);
        if (name) return sanitizeExcelText(`${name} (CIN: XXXX)`);
        return 'Company Name (CIN: XXXX)';
    })();

    const styleHeaderRow = (ws: ExcelJS.Worksheet, rowNum: number, startCol: number, endCol: number, fillArgb: string) => {
        const r = ws.getRow(rowNum);
        r.height = 26;
        for (let c = startCol; c <= endCol; c++) {
            const cell = r.getCell(c);
            cell.font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FFFFFFFF' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: fillArgb } };
            cell.alignment = { horizontal: c === startCol ? 'left' : 'center', vertical: 'middle', wrapText: true };
            cell.border = THIN_GRID_BORDER;
        }
    };

    const writeSheetBanner = (ws: ExcelJS.Worksheet, subtitle: string) => {
        ws.getColumn(1).width = 3; // Blank margin Column A
        ws.getRow(1).height = 23;
        ws.getRow(2).height = 18;
        const c1 = ws.getCell('B1');
        c1.value = companyTitle;
        c1.font = { name: FONT_NAME, bold: true, size: 13, color: { argb: 'FF0F172A' } };
        const c2 = ws.getCell('B2');
        c2.value = sanitizeExcelText(subtitle);
        c2.font = { name: FONT_NAME, bold: true, size: 11, color: { argb: 'FF334155' } };
    };

    // ---------- Sheet 1: Lead Sheet (Starts at Col B, Row 4 Header, Rows 5+ Data) ----------
    const leadSheet = workbook.addWorksheet('Lead Sheet', {
        properties: { tabColor: { argb: 'FF1E3A8A' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(leadSheet, 'Leases - Lead sheet');
    const leadWidths = [3, 22, 30, 18, 14, 15, 20, 14, 16, 24, 26, 22, 22, 20];
    leadWidths.forEach((w, idx) => { leadSheet.getColumn(idx + 1).width = w; });

    const leadHeaders = [
        'Lease ID', 'Contract Title', 'Commencement Date', 'Frequency',
        'Discount Rate', 'Effective Periodic Rate', 'Term (Months)', 'Reporting Date',
        'ROU Asset (Reporting Date)', 'Lease Liability (Reporting Date)',
        'Total Interest Expense', 'Total Depreciation', 'Link to Details',
    ];
    leadHeaders.forEach((h, idx) => {
        leadSheet.getRow(4).getCell(idx + 2).value = h;
    });
    styleHeaderRow(leadSheet, 4, 2, 14, 'FF0F172A');

    // ---------- Sheet 2: Consolidated Schedule (Col B..M, Row 4 Group Header, Row 5 Header, Rows 6+ Data) ----------
    const consolidatedSheet = workbook.addWorksheet('Consolidated Schedule', {
        properties: { tabColor: { argb: 'FF0369A1' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(consolidatedSheet, 'Consolidated Lease working');
    const hasAnyPortfolioTerm = opts.leases.some(l =>
        Array.isArray(l.schedule) && l.schedule.some(r => r.isTerminationRow === true)
    );
    const consWidths = hasAnyPortfolioTerm
        ? [3, 16, 20, 18, 18, 18, 20, 20, 18, 20, 20, 20, 52]
        : [3, 16, 20, 18, 18, 18, 20, 20, 18, 20];
    consWidths.forEach((w, idx) => { consolidatedSheet.getColumn(idx + 1).width = w; });

    // Row 4 grouped super-headers (C4:G4 = Lease liability, H4:J4 = Right of use)
    consolidatedSheet.mergeCells('C4:G4');
    consolidatedSheet.getCell('C4').value = 'Lease liability';
    consolidatedSheet.mergeCells('H4:J4');
    consolidatedSheet.getCell('H4').value = 'Right of use';
    styleHeaderRow(consolidatedSheet, 4, 3, 10, 'FF0F172A');
    consolidatedSheet.getCell('C4').alignment = { horizontal: 'center', vertical: 'middle' };
    consolidatedSheet.getCell('H4').alignment = { horizontal: 'center', vertical: 'middle' };

    const consHeaders = hasAnyPortfolioTerm
        ? [
            'Calendar Month', 'Total Opening Liab', 'Total Payment', 'Total Interest',
            'Total Principal', 'Total Closing Liab', 'Total Opening ROU', 'Total Depreciation',
            'Total Closing ROU', 'Liab Derec. (Term.)', 'ROU Derec. (Term.)', 'Termination / Audit Note',
        ]
        : [
            'Calendar Month', 'Total Opening Liab', 'Total Payment', 'Total Interest',
            'Total Principal', 'Total Closing Liab', 'Total Opening ROU', 'Total Depreciation',
            'Total Closing ROU',
        ];
    consHeaders.forEach((h, idx) => {
        consolidatedSheet.getRow(5).getCell(idx + 2).value = h;
    });
    styleHeaderRow(consolidatedSheet, 5, 2, consHeaders.length + 1, 'FF0F172A');

    const consolidatedByMonth = new Map<string, {
        opening: number;
        payment: number;
        interest: number;
        principal: number;
        closing: number;
        openingRou: number;
        depreciation: number;
        closingRou: number;
        liabDerec: number;
        rouDerec: number;
        openRefs: Array<{ escapedTab: string; row: number }>;
        closeRefs: Array<{ escapedTab: string; row: number }>;
        nonTermRefs: Array<{ escapedTab: string; row: number }>;
        termRefs: Array<{ escapedTab: string; row: number; title: string; liab: number; rou: number; penalty: number }>;
    }>();

    // ---------- Individual Lease Working Sheets (Rows 4–7 Summary of Lease Terms, Row 9 Group Header, Row 10 Header, Rows 11+ Schedule) ----------
    const SCHED_START_ROW = 11;

    opts.leases.forEach((lease, lIndex) => {
        const leadRowNum = lIndex + 5; // Lead Sheet data starts at Row 5
        const safeTitle = sanitizeExcelText(lease.title || `Lease ${lIndex + 1}`);
        const leaseIdSafe = sanitizeExcelText(lease.id || `LSE-${(lIndex + 1).toString().padStart(3, '0')}`);
        let safeTabName = `${lease.id || 'Lease'} - ${lease.title || lIndex + 1}`.replace(/[\*\?\/\\\[\]\:']/g, '').trim();
        if (!safeTabName) safeTabName = `Lease ${lIndex + 1}`;
        if (safeTabName.length > 30) safeTabName = safeTabName.substring(0, 30).trim();
        let tabName = safeTabName;
        let suffix = 1;
        while (workbook.getWorksheet(tabName)) {
            tabName = `${safeTabName.substring(0, 25)} (${suffix})`;
            suffix++;
        }
        const escapedTab = tabName.replace(/'/g, "''");
        const leadRateRef = `'Lead Sheet'!$G$${leadRowNum}`;
        const scheduleRows = Array.isArray(lease.schedule) ? lease.schedule : [];
        const leaseIsExempt = Boolean(lease.isExempt) || (scheduleRows.length > 0 && Boolean(scheduleRows[0].isExemptExpense));
        const leaseHasTerm = !leaseIsExempt && scheduleRows.some(r => r.isTerminationRow === true);
        const leaseHasMod = !leaseIsExempt && Array.isArray(lease.modificationHistory) && lease.modificationHistory.length > 0;
        const leaseTabColor = leaseIsExempt
            ? 'FF7C3AED'
            : (leaseHasTerm ? 'FFDC2626' : (leaseHasMod ? 'FFD97706' : 'FF10B981'));

        const scheduleSheet = workbook.addWorksheet(tabName, {
            properties: { tabColor: { argb: leaseTabColor } },
            pageSetup: CLEAN_PAGE_SETUP,
        });
        writeSheetBanner(scheduleSheet, leaseIsExempt ? `Exempt Lease Working (Ind AS 116.5-6) - ${tabName}` : `Lease working - ${tabName}`);
        const leaseWidths = leaseIsExempt
            ? [3, 17, 15, 22, 24, 24, 26, 40]
            : [3, 17, 15, 20, 18, 20, 20, 20, 20, 18, 20];
        leaseWidths.forEach((w, idx) => { scheduleSheet.getColumn(idx + 1).width = w; });

        const paymentFrequency = lease.paymentFrequency || 'MONTHLY';
        const paymentTiming = lease.paymentTiming || 'END';
        const ibrType = lease.ibrType || 'ANNUALISED';
        const periodsPerYear = FREQ_MAP[paymentFrequency] || 12;
        const periodicRate = computePeriodicRate(lease.discountRate, periodsPerYear, ibrType);
        const rateNum = periodicRate.toNumber();
        const commDate = lease.commencementDate ? parseIsoDateUTC(lease.commencementDate) : null;
        const firstRowAdvDay0 = !leaseIsExempt && detectAdvanceDay0Row(scheduleRows[0], 0, paymentTiming);
        const day0Amt = firstRowAdvDay0 ? safeNum(scheduleRows[0]?.payment) : 0;

        if (leaseIsExempt) {
            const exType = lease.exemptionType === 'LOW_VALUE' ? 'LOW_VALUE' : 'SHORT_TERM';
            const exTitle = exType === 'LOW_VALUE'
                ? 'LOW-VALUE ASSET EXEMPTION (Ind AS 116.5(b))'
                : 'SHORT-TERM LEASE EXEMPTION (Ind AS 116.5(a))';
            const exBasisLabel = exType === 'LOW_VALUE'
                ? 'Low-Value Asset — Straight-Line P&L (116.6)'
                : 'Short-Term Lease — Straight-Line P&L (116.6)';

            // Summary of Exempt Lease Terms (Rows 4–7, Col B..H)
            scheduleSheet.mergeCells('B4:H4');
            scheduleSheet.getCell('B4').value = `Summary of Exempt Lease Terms — ${exTitle}`;
            scheduleSheet.getCell('B4').font = { bold: true, color: { argb: 'FF4C1D95' } };
            scheduleSheet.getCell('B4').fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF5F3FF' } };

            scheduleSheet.getCell('B5').value = 'Contract Title';
            scheduleSheet.getCell('B5').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.mergeCells('C5:D5');
            scheduleSheet.getCell('C5').value = safeTitle;
            scheduleSheet.getCell('E5').value = 'Lease ID / Scope';
            scheduleSheet.getCell('E5').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('F5').value = `${leaseIdSafe} (${lease.scope || 'OTHER'})`;
            scheduleSheet.getCell('G5').value = 'Recognition Basis';
            scheduleSheet.getCell('G5').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('H5').value = 'Off-Balance Sheet (Zero ROU / Zero Liability)';

            scheduleSheet.getCell('B6').value = 'Commencement';
            scheduleSheet.getCell('B6').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('C6').value = commDate ? formatDdMmYyyy(commDate) : 'N/A';
            scheduleSheet.getCell('D6').value = `${lease.termMonths} months`;
            scheduleSheet.getCell('E6').value = 'Frequency / Timing';
            scheduleSheet.getCell('E6').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('F6').value = `${paymentFrequency} / ${paymentTiming}`;
            scheduleSheet.getCell('G6').value = 'Discounting (IBR)';
            scheduleSheet.getCell('G6').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('H6').value = 'N/A — Straight-Line Expense (Ind AS 116.6)';

            scheduleSheet.getCell('B7').value = 'Base Payment';
            scheduleSheet.getCell('B7').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('C7').value = safeNum(lease.monthlyPayment);
            scheduleSheet.getCell('C7').numFmt = DISC_NUM_FMT;
            scheduleSheet.getCell('D7').value = 'Initial Liab / ROU';
            scheduleSheet.getCell('D7').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.getCell('E7').value = 0;
            scheduleSheet.getCell('E7').numFmt = DISC_NUM_FMT;
            scheduleSheet.getCell('F7').value = 'Exemption Class';
            scheduleSheet.getCell('F7').font = { bold: true, color: { argb: 'FF475569' } };
            scheduleSheet.mergeCells('G7:H7');
            scheduleSheet.getCell('G7').value = exTitle;

            // Row 9 Group Header & Row 10 Column Headers (B..H)
            scheduleSheet.getCell('B9').value = 'Exempt Working';
            scheduleSheet.getCell('B9').font = { bold: true, color: { argb: 'FF4C1D95' } };
            scheduleSheet.mergeCells('D9:H9');
            scheduleSheet.getCell('D9').value = 'Straight-Line Operating Lease Expense & Prepaid / (Accrued) Rent (Ind AS 116.6)';
            styleHeaderRow(scheduleSheet, 9, 4, 8, 'FF4C1D95');
            scheduleSheet.getCell('D9').alignment = { horizontal: 'center', vertical: 'middle' };

            const exHeaders = [
                'Period', 'Date', 'Scheduled Cash Payment', 'Straight-Line Expense (P&L)',
                'Periodic Prepaid / (Accrued)', 'Cumulative Prepaid / (Accrued)', 'Accounting Basis',
            ];
            exHeaders.forEach((h, idx) => { scheduleSheet.getRow(10).getCell(idx + 2).value = h; });
            styleHeaderRow(scheduleSheet, 10, 2, 8, 'FF4C1D95');

            const lastExRow = SCHED_START_ROW + scheduleRows.length - 1;
            const totalExCash = scheduleRows.reduce((s, r) => s + safeNum(r.payment), 0);
            const fallbackSl = scheduleRows.length > 0 ? totalExCash / scheduleRows.length : 0;
            let runningPrepaid = 0;

            scheduleRows.forEach((row, index) => {
                const excelRow = index + SCHED_START_ROW;
                const pay = safeNum(row.payment);
                const slExp = row.straightLineExpense != null ? safeNum(row.straightLineExpense) : fallbackSl;
                const diff = pay - slExp;
                runningPrepaid += diff;

                const rObj = scheduleSheet.getRow(excelRow);
                rObj.getCell(2).value = row.period;
                rObj.getCell(3).value = row.date ? formatDdMmYyyy(row.date) : '';
                rObj.getCell(4).value = pay;
                rObj.getCell(5).value = {
                    formula: `SUM($D$${SCHED_START_ROW}:$D$${lastExRow})/COUNTA($B$${SCHED_START_ROW}:$B$${lastExRow})`,
                    result: Number(slExp.toFixed(2)),
                } as any;
                rObj.getCell(6).value = { formula: `D${excelRow}-E${excelRow}`, result: Number(diff.toFixed(2)) } as any;
                rObj.getCell(7).value = index === 0
                    ? ({ formula: `F${excelRow}`, result: Number(runningPrepaid.toFixed(2)) } as any)
                    : ({ formula: `G${excelRow - 1}+F${excelRow}`, result: Number(runningPrepaid.toFixed(2)) } as any);
                rObj.getCell(8).value = exBasisLabel;
                for (let c = 4; c <= 7; c++) rObj.getCell(c).numFmt = DISC_NUM_FMT;
            });

            const exTotRowNum = lastExRow + 1;
            if (scheduleRows.length > 0) {
                const totR = scheduleSheet.getRow(exTotRowNum);
                totR.getCell(2).value = 'TOTAL';
                totR.getCell(3).value = `${scheduleRows.length} periods`;
                totR.getCell(4).value = { formula: `SUM(D${SCHED_START_ROW}:D${lastExRow})`, result: Number(totalExCash.toFixed(2)) } as any;
                totR.getCell(5).value = { formula: `SUM(E${SCHED_START_ROW}:E${lastExRow})`, result: Number(totalExCash.toFixed(2)) } as any;
                totR.getCell(6).value = { formula: `SUM(F${SCHED_START_ROW}:F${lastExRow})`, result: 0 } as any;
                totR.getCell(7).value = { formula: `G${lastExRow}`, result: 0 } as any;
                totR.getCell(8).value = 'Total Cash Outflow = Total Straight-Line P&L Expense';
                for (let c = 2; c <= 8; c++) {
                    totR.getCell(c).font = { name: FONT_NAME, size: 10, bold: true };
                    totR.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF5F3FF' } };
                    if (c >= 4 && c <= 7) totR.getCell(c).numFmt = DISC_NUM_FMT;
                }
                const chkR = scheduleSheet.getRow(exTotRowNum + 1);
                chkR.getCell(2).value = 'Audit Check';
                chkR.getCell(3).value = 'Cash − Expense = 0';
                chkR.getCell(5).value = { formula: `ROUND(D${exTotRowNum}-E${exTotRowNum},2)`, result: 0 } as any;
                chkR.getCell(7).value = { formula: `ROUND(G${lastExRow},2)`, result: 0 } as any;
                chkR.getCell(8).value = 'Off-balance-sheet exemption per Ind AS 116.5–6 (0 ROU, 0 Lease Liability)';
                for (let c = 2; c <= 8; c++) {
                    chkR.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
                    chkR.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
                }
                chkR.getCell(5).numFmt = DISC_NUM_FMT;
                chkR.getCell(7).numFmt = DISC_NUM_FMT;
                applyTableBorders(scheduleSheet, 4, 7, 2, 8);
                applyTableBorders(scheduleSheet, 9, exTotRowNum + 1, 2, 8, [exTotRowNum]);
            }
            const backCellEx = scheduleSheet.getCell(`B${exTotRowNum + 3}`);
            backCellEx.value = {
                formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
                result: 'Back to Lead Sheet',
            } as any;
            backCellEx.font = { name: FONT_NAME, size: 10, color: { argb: 'FF2563EB' }, underline: true };

            // Populate Lead Sheet row for exempt lease (0 ROU, 0 Liability, 0 Interest, 0 Depreciation)
            const lrEx = leadSheet.getRow(leadRowNum);
            lrEx.getCell(2).value = leaseIdSafe;
            lrEx.getCell(3).value = `${safeTitle} [Exempt: ${exType === 'LOW_VALUE' ? 'Low-Value' : 'Short-Term'}]`;
            lrEx.getCell(4).value = commDate ? formatDdMmYyyy(commDate) : 'N/A';
            lrEx.getCell(5).value = paymentFrequency;
            lrEx.getCell(6).value = 0;
            lrEx.getCell(6).numFmt = '0.00%';
            lrEx.getCell(7).value = 0;
            lrEx.getCell(7).numFmt = '0.000000%';
            lrEx.getCell(8).value = lease.termMonths;
            lrEx.getCell(9).value = formatDdMmYyyy(reportingDateIso);
            lrEx.getCell(10).value = 0;
            lrEx.getCell(11).value = 0;
            lrEx.getCell(12).value = 0;
            lrEx.getCell(13).value = 0;
            [10, 11, 12, 13].forEach(c => { lrEx.getCell(c).numFmt = DISC_NUM_FMT; });
            const linkExCell = lrEx.getCell(14);
            linkExCell.value = {
                formula: `HYPERLINK("#'${escapedTab}'!A1","Go to Working")`,
                result: 'Go to Working',
            } as any;
            linkExCell.font = { color: { argb: 'FF7C3AED' }, underline: true };
            return;
        }

        // Populate Summary of lease terms (Rows 4–7)
        scheduleSheet.mergeCells('B4:K4');
        scheduleSheet.getCell('B4').value = 'Summary of lease terms';
        scheduleSheet.getCell('B4').font = { bold: true, color: { argb: 'FF0F172A' } };
        scheduleSheet.getCell('B4').fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };

        scheduleSheet.getCell('B5').value = 'Contract Title';
        scheduleSheet.getCell('B5').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.mergeCells('C5:D5');
        scheduleSheet.getCell('C5').value = safeTitle;
        scheduleSheet.getCell('E5').value = 'Lease ID / Scope';
        scheduleSheet.getCell('E5').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.mergeCells('F5:G5');
        scheduleSheet.getCell('F5').value = `${leaseIdSafe} (${lease.scope || 'PROPERTY'} • ${lease.status || 'ACTIVE'})`;
        scheduleSheet.getCell('H5').value = 'Initial Liability';
        scheduleSheet.getCell('H5').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('I5').value = scheduleRows.length > 0
            ? ({ formula: `D${SCHED_START_ROW}`, result: safeNum(lease.initialLiability) } as any)
            : safeNum(lease.initialLiability);
        scheduleSheet.getCell('I5').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('J5').value = 'Annual IBR';
        scheduleSheet.getCell('J5').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('K5').value = { formula: `'Lead Sheet'!F${leadRowNum}`, result: safeNum(lease.discountRate) / 100 } as any;
        scheduleSheet.getCell('K5').numFmt = '0.00%';

        scheduleSheet.getCell('B6').value = 'Commencement';
        scheduleSheet.getCell('B6').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('C6').value = commDate ? formatDdMmYyyy(commDate) : 'N/A';
        scheduleSheet.getCell('D6').value = `${lease.termMonths} months`;
        scheduleSheet.getCell('E6').value = 'Frequency / Timing';
        scheduleSheet.getCell('E6').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.mergeCells('F6:G6');
        scheduleSheet.getCell('F6').value = `${paymentFrequency} / ${paymentTiming}${firstRowAdvDay0 ? ' (Day-0 Advance)' : ''}`;
        scheduleSheet.getCell('H6').value = 'Initial ROU Asset';
        scheduleSheet.getCell('H6').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('I6').value = scheduleRows.length > 0
            ? ({ formula: `I${SCHED_START_ROW}`, result: safeNum(lease.initialROU) } as any)
            : safeNum(lease.initialROU);
        scheduleSheet.getCell('I6').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('J6').value = 'Periodic Rate';
        scheduleSheet.getCell('J6').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('K6').value = { formula: `'Lead Sheet'!G${leadRowNum}`, result: rateNum } as any;
        scheduleSheet.getCell('K6').numFmt = '0.000000%';

        scheduleSheet.getCell('B7').value = 'Base Payment';
        scheduleSheet.getCell('B7').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('C7').value = safeNum(lease.monthlyPayment);
        scheduleSheet.getCell('C7').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('D7').value = day0Amt > 0 ? 'Day-0 Adv (in ROU)' : 'IDC / Prepaid';
        scheduleSheet.getCell('D7').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('E7').value = day0Amt > 0 ? day0Amt : (safeNum(lease.initialDirectCosts) + safeNum(lease.prepaidLeasePayments));
        scheduleSheet.getCell('E7').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('F7').value = 'Security Deposit';
        scheduleSheet.getCell('F7').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('G7').value = safeNum(lease.securityDeposit);
        scheduleSheet.getCell('G7').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('H7').value = 'Restoration PV';
        scheduleSheet.getCell('H7').font = { bold: true, color: { argb: 'FF475569' } };
        scheduleSheet.getCell('I7').value = safeNum(lease.restorationCosts);
        scheduleSheet.getCell('I7').numFmt = ACCT_NUM_FMT;
        scheduleSheet.getCell('J7').value = 'Status / Exit';
        scheduleSheet.getCell('J7').font = { bold: true, color: { argb: 'FF475569' } };
        const termRowInLease = scheduleRows.find(r => r.isTerminationRow === true);
        scheduleSheet.getCell('K7').value = termRowInLease
            ? `TERMINATED (${termRowInLease.date ? formatDdMmYyyy(termRowInLease.date) : ''})`
            : (lease.status || 'ACTIVE');

        // Row 9: Lease working + grouped super-headers (D9:H9 = Lease liability, I9:K9 = Right of use)
        scheduleSheet.getCell('B9').value = 'Lease working';
        scheduleSheet.getCell('B9').font = { bold: true, color: { argb: 'FF0F172A' } };
        scheduleSheet.mergeCells('D9:H9');
        scheduleSheet.getCell('D9').value = 'Lease liability';
        scheduleSheet.mergeCells('I9:K9');
        scheduleSheet.getCell('I9').value = 'Right of use';
        styleHeaderRow(scheduleSheet, 9, 4, 11, 'FF0F172A');
        scheduleSheet.getCell('D9').alignment = { horizontal: 'center', vertical: 'middle' };
        scheduleSheet.getCell('I9').alignment = { horizontal: 'center', vertical: 'middle' };

        // Row 10: Schedule column headers (B10:K10)
        const leaseHeaders = [
            'Period', 'Date', 'Opening Liab', 'Payment', 'Interest Expense',
            'Principal Repaid', 'Closing Liab', 'Opening ROU', 'Depreciation', 'Closing ROU',
        ];
        leaseHeaders.forEach((h, idx) => {
            scheduleSheet.getRow(10).getCell(idx + 2).value = h;
        });
        styleHeaderRow(scheduleSheet, 10, 2, 11, 'FF0F172A');

        // Detect last modification breakpoint so historical pre-modification periods stay frozen at original IBR
        let lastModBreakpointIdx = -1;
        for (let idx = 1; idx < scheduleRows.length; idx++) {
            const p = scheduleRows[idx - 1];
            const cur = scheduleRows[idx];
            if (
                cur.isModificationPoint === true ||
                Math.abs(cur.openingBalance - p.closingBalance) > 0.01 ||
                Math.abs((cur.openingRou ?? 0) - (p.closingRou ?? 0)) > 0.01
            ) {
                lastModBreakpointIdx = idx;
            }
        }

        scheduleRows.forEach((row, index) => {
            const excelRow = index + SCHED_START_ROW;
            const prevRow = index > 0 ? scheduleRows[index - 1] : null;
            const isTermRow = row.isTerminationRow === true;
            const hasBreakpoint = prevRow != null && (
                row.isModificationPoint === true ||
                Math.abs(row.openingBalance - prevRow.closingBalance) > 0.01 ||
                Math.abs((row.openingRou ?? 0) - (prevRow.closingRou ?? 0)) > 0.01
            );
            const isHistoricalBeforeMod = lastModBreakpointIdx > 0 && index < lastModBreakpointIdx;

            const rObj = scheduleSheet.getRow(excelRow);
            rObj.getCell(2).value = row.period; // B: Period
            rObj.getCell(3).value = row.date ? formatDdMmYyyy(row.date) : ''; // C: Date
            rObj.getCell(4).value = row.openingBalance; // D: Opening Liab
            rObj.getCell(5).value = row.payment; // E: Payment
            rObj.getCell(6).value = row.interest; // F: Interest Expense
            rObj.getCell(9).value = row.openingRou ?? 0; // I: Opening ROU
            rObj.getCell(10).value = row.depreciation ?? 0; // J: Depreciation

            if (index > 0 && !hasBreakpoint) {
                scheduleSheet.getCell(`D${excelRow}`).value = { formula: `H${excelRow - 1}`, result: row.openingBalance } as any;
                scheduleSheet.getCell(`I${excelRow}`).value = { formula: `K${excelRow - 1}`, result: row.openingRou ?? 0 } as any;
            }

            const isLastRow = index === scheduleRows.length - 1;
            const isAdvanceDay0 = detectAdvanceDay0Row(row, index, paymentTiming);
            const principalVal = isTermRow
                ? safeNum(row.openingBalance)
                : (isAdvanceDay0
                    ? 0
                    : Math.max(0, new Decimal(safeNum(row.payment)).minus(safeNum(row.interest)).toNumber()));

            if (isTermRow) {
                scheduleSheet.getCell(`F${excelRow}`).value = 0;
            } else if (isLastRow || hasBreakpoint || isHistoricalBeforeMod) {
                scheduleSheet.getCell(`F${excelRow}`).value = row.interest;
            } else {
                scheduleSheet.getCell(`F${excelRow}`).value = {
                    formula: buildInterestFormula(excelRow, leadRateRef, paymentTiming, {
                        openingCol: 'D',
                        paymentCol: 'E',
                        paymentDayOfMonth: lease.paymentDayOfMonth,
                        isAdvanceDay0,
                    }),
                    result: row.interest,
                } as any;
            }
            // Principal Repaid is always non-negative (>= 0): during Day-0 Advance P1 (capitalized to ROU)
            // and Rent-Free months (Payment = 0), Principal Repaid is 0 and accrued interest capitalises into Closing Liab.
            scheduleSheet.getCell(`G${excelRow}`).value = isTermRow
                ? { formula: `D${excelRow}`, result: safeNum(row.openingBalance) } as any
                : (isAdvanceDay0
                    ? 0
                    : { formula: `MAX(0,E${excelRow}-F${excelRow})`, result: principalVal } as any);
            scheduleSheet.getCell(`H${excelRow}`).value = isTermRow
                ? 0
                : (isAdvanceDay0
                    ? { formula: `D${excelRow}+F${excelRow}`, result: row.closingBalance } as any
                    : { formula: `D${excelRow}+F${excelRow}-E${excelRow}`, result: row.closingBalance } as any);
            scheduleSheet.getCell(`K${excelRow}`).value = isTermRow
                ? 0
                : ({
                    formula: `I${excelRow}-J${excelRow}`,
                    result: row.closingRou ?? 0,
                } as any);

            for (let c = 4; c <= 11; c++) {
                rObj.getCell(c).numFmt = ACCT_NUM_FMT;
            }

            if (isTermRow) {
                for (let c = 2; c <= 11; c++) {
                    const cell = rObj.getCell(c);
                    cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEE2E2' } };
                    cell.font = { bold: true, color: { argb: 'FF991B1B' } };
                }
            }

            // Accumulate into Consolidated Schedule (by YYYY-MM) with live cell refs
            // Avoid double-counting Opening/Closing if a lease terminates in the same YYYY-MM as its last regular period
            const monthKey = (row.date && row.date.length >= 7)
                ? row.date.substring(0, 7)
                : `P${String(index + 1).padStart(4, '0')}`;
            const cur = consolidatedByMonth.get(monthKey) || {
                opening: 0, payment: 0, interest: 0, principal: 0,
                closing: 0, openingRou: 0, depreciation: 0, closingRou: 0,
                liabDerec: 0, rouDerec: 0,
                openRefs: [], closeRefs: [], nonTermRefs: [], termRefs: [],
            };
            const prevSameLeaseCloseIdx = cur.closeRefs.findIndex(r => r.escapedTab === escapedTab);
            if (isTermRow && prevSameLeaseCloseIdx >= 0) {
                // Same-month termination: keep prior regular row in openRefs, replace closeRefs with termination row (0)
                const prevRowObj = scheduleRows[index - 1];
                if (prevRowObj) {
                    cur.closing -= safeNum(prevRowObj.closingBalance);
                    cur.closingRou -= safeNum(prevRowObj.closingRou);
                }
                cur.closeRefs[prevSameLeaseCloseIdx] = { escapedTab, row: excelRow };
                cur.closing += safeNum(row.closingBalance);
                cur.closingRou += safeNum(row.closingRou);
            } else {
                cur.opening += safeNum(row.openingBalance);
                cur.closing += safeNum(row.closingBalance);
                cur.openingRou += safeNum(row.openingRou);
                cur.closingRou += safeNum(row.closingRou);
                cur.openRefs.push({ escapedTab, row: excelRow });
                cur.closeRefs.push({ escapedTab, row: excelRow });
            }
            if (isTermRow) {
                const tLiab = safeNum(row.openingBalance);
                const tRou = safeNum(row.openingRou);
                const tPen = safeNum(row.payment);
                cur.liabDerec += tLiab;
                cur.rouDerec += tRou;
                cur.termRefs.push({
                    escapedTab,
                    row: excelRow,
                    title: safeTitle,
                    liab: tLiab,
                    rou: tRou,
                    penalty: tPen,
                });
            } else {
                cur.payment += safeNum(row.payment);
                cur.interest += safeNum(row.interest);
                cur.principal += principalVal;
                cur.depreciation += safeNum(row.depreciation);
                cur.nonTermRefs.push({ escapedTab, row: excelRow });
            }
            consolidatedByMonth.set(monthKey, cur);
        });

        const lastSchedRowForTotals = SCHED_START_ROW + scheduleRows.length - 1;
        const leaseTotRowNum = lastSchedRowForTotals + 1;
        if (scheduleRows.length > 0) {
            const lTot = scheduleSheet.getRow(leaseTotRowNum);
            lTot.getCell(2).value = 'TOTAL';
            lTot.getCell(3).value = `${scheduleRows.length} periods`;
            lTot.getCell(5).value = { formula: `SUM(E${SCHED_START_ROW}:E${lastSchedRowForTotals})` } as any;
            lTot.getCell(6).value = { formula: `SUM(F${SCHED_START_ROW}:F${lastSchedRowForTotals})` } as any;
            lTot.getCell(7).value = { formula: `SUM(G${SCHED_START_ROW}:G${lastSchedRowForTotals})` } as any;
            lTot.getCell(10).value = { formula: `SUM(J${SCHED_START_ROW}:J${lastSchedRowForTotals})` } as any;
            for (let c = 2; c <= 11; c++) {
                const cell = lTot.getCell(c);
                cell.font = { name: FONT_NAME, size: 10, bold: true };
                cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
                if (c >= 4) cell.numFmt = ACCT_NUM_FMT;
            }
            const lChkRow = scheduleSheet.getRow(leaseTotRowNum + 1);
            lChkRow.getCell(2).value = 'Audit Check';
            lChkRow.getCell(3).value = 'Closing Liab & ROU = 0';
            lChkRow.getCell(8).value = { formula: `ROUND(H${lastSchedRowForTotals},2)`, result: 0 } as any;
            lChkRow.getCell(11).value = { formula: `ROUND(K${lastSchedRowForTotals},2)`, result: 0 } as any;
            for (let c = 2; c <= 11; c++) {
                lChkRow.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
                lChkRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
            }
            lChkRow.getCell(8).numFmt = ACCT_NUM_FMT;
            lChkRow.getCell(11).numFmt = ACCT_NUM_FMT;
            applyTableBorders(scheduleSheet, 4, 7, 2, 11);
            applyTableBorders(scheduleSheet, 9, leaseTotRowNum + 1, 2, 11, [leaseTotRowNum]);
        }

        const hasRentFreeRows = scheduleRows.some(r => !r.isTerminationRow && safeNum(r.payment) === 0 && safeNum(r.interest) > 0);
        let noteOffset = 2;
        if (firstRowAdvDay0 || hasRentFreeRows) {
            const noteParts: string[] = [];
            if (firstRowAdvDay0) {
                noteParts.push('Advance Lease (Ind AS 116.26): Period 1 Day-0 payment is capitalized directly to ROU Asset (cell E7) and excluded from Opening Liability; Period 1 accrues interest onto Closing Liability (Principal Repaid = 0).');
            }
            if (hasRentFreeRows) {
                noteParts.push('Rent-Free Period (Ind AS 116.36(a)): During zero-payment holiday periods, accrued interest capitalises into Closing Lease Liability (Principal Repaid = 0).');
            }
            const noteRow = leaseTotRowNum + 2;
            scheduleSheet.mergeCells(`B${noteRow}:K${noteRow}`);
            const noteCell = scheduleSheet.getCell(`B${noteRow}`);
            noteCell.value = `Note: ${noteParts.join(' ')}`;
            noteCell.font = { name: FONT_NAME, size: 9, italic: true, color: { argb: 'FF475569' } };
            noteCell.alignment = { wrapText: true, vertical: 'middle' };
            scheduleSheet.getRow(noteRow).height = 24;
            noteOffset = 4;
        }
        const backLinkRowNum = leaseTotRowNum + noteOffset;
        const linkCell = scheduleSheet.getCell(`B${backLinkRowNum}`);
        linkCell.value = {
            formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
            result: 'Back to Lead Sheet',
        } as any;
        linkCell.font = { name: FONT_NAME, size: 10, color: { argb: 'FF2563EB' }, underline: true };

        // Frequency-aware Reporting Date match (matching reporting.ts 1:1: pre-commencement = 0;
        // commenced but before first schedule row date = initialROU / initialLiability; else matched row closing)
        let closingRou = 0;
        let closingLiab = 0;
        let closingRouFormula: string | null = null;
        let closingLiabFormula: string | null = null;

        if (scheduleRows.length > 0) {
            if (commDate && reportingDate < commDate) {
                closingRou = 0;
                closingLiab = 0;
            } else {
                const hasAllDates = scheduleRows.every(r => Boolean(r.date));
                let matchingIdx = -1;
                if (hasAllDates) {
                    for (let i = 0; i < scheduleRows.length; i++) {
                        if (parseIsoDateUTC(scheduleRows[i].date!) <= reportingDate) {
                            matchingIdx = i;
                        } else {
                            break;
                        }
                    }
                } else if (commDate) {
                    const elapsed = computeElapsedPeriods(commDate, reportingDate, periodsPerYear);
                    matchingIdx = elapsed > 0 ? Math.min(elapsed - 1, scheduleRows.length - 1) : -1;
                }

                if (matchingIdx >= 0) {
                    const rowData = scheduleRows[matchingIdx];
                    const matchedRowExcelNum = matchingIdx + SCHED_START_ROW;
                    closingRou = safeNum(rowData?.closingRou);
                    closingLiab = safeNum(rowData?.closingBalance);
                    closingRouFormula = `'${escapedTab}'!K${matchedRowExcelNum}`;
                    closingLiabFormula = `'${escapedTab}'!H${matchedRowExcelNum}`;
                } else {
                    // Commenced on/before reportingDate, before Period 1 row date -> initial carrying balances
                    closingRou = safeNum(lease.initialROU);
                    closingLiab = safeNum(lease.initialLiability);
                    closingRouFormula = `'${escapedTab}'!I${SCHED_START_ROW}`;
                    closingLiabFormula = `'${escapedTab}'!D${SCHED_START_ROW}`;
                }
            }
        }

        const totalLeaseInterest = leaseIsExempt ? 0 : scheduleRows.reduce((s, r) => s + safeNum(r.interest), 0);
        const totalLeaseDep = leaseIsExempt ? 0 : scheduleRows.reduce((s, r) => s + safeNum(r.depreciation), 0);
        const lastSchedRow = scheduleRows.length + SCHED_START_ROW - 1;
        const annualRateDec = safeNum(lease.discountRate) / 100;
        const periodicRateFormula = ibrType === 'PERIOD_SPECIFIC'
            ? `F${leadRowNum}`
            : `(1+F${leadRowNum})^(1/${periodsPerYear})-1`;

        const lr = leadSheet.getRow(leadRowNum);
        lr.getCell(2).value = leaseIdSafe; // B
        lr.getCell(3).value = safeTitle; // C
        lr.getCell(4).value = commDate ? formatDdMmYyyy(commDate) : 'N/A'; // D
        lr.getCell(5).value = paymentFrequency; // E
        lr.getCell(6).value = annualRateDec; // F
        lr.getCell(6).numFmt = '0.00%';
        lr.getCell(7).value = { formula: periodicRateFormula, result: rateNum } as any; // G
        lr.getCell(7).numFmt = '0.000000%';
        lr.getCell(8).value = lease.termMonths; // H
        lr.getCell(9).value = formatDdMmYyyy(reportingDateIso); // I
        lr.getCell(10).value = closingRouFormula != null
            ? ({ formula: closingRouFormula, result: Number(closingRou.toFixed(2)) } as any)
            : 0; // J
        lr.getCell(11).value = closingLiabFormula != null
            ? ({ formula: closingLiabFormula, result: Number(closingLiab.toFixed(2)) } as any)
            : 0; // K
        lr.getCell(12).value = (scheduleRows.length > 0 && !leaseIsExempt)
            ? ({ formula: `SUM('${escapedTab}'!F${SCHED_START_ROW}:F${lastSchedRow})`, result: Number(totalLeaseInterest.toFixed(2)) } as any)
            : 0; // L
        lr.getCell(13).value = (scheduleRows.length > 0 && !leaseIsExempt)
            ? ({ formula: `SUM('${escapedTab}'!J${SCHED_START_ROW}:J${lastSchedRow})`, result: Number(totalLeaseDep.toFixed(2)) } as any)
            : 0; // M
        [10, 11, 12, 13].forEach(c => { lr.getCell(c).numFmt = DISC_NUM_FMT; });

        const linkLeadCell = lr.getCell(14); // N
        linkLeadCell.value = {
            formula: `HYPERLINK("#'${escapedTab}'!A1","Go to Working")`,
            result: 'Go to Working',
        } as any;
        linkLeadCell.font = { color: { argb: 'FF2563EB' }, underline: true };
    });

    const lastLeadDataRow = opts.leases.length + 4;
    const leadTotalRowNum = opts.leases.length + 5;
    if (opts.leases.length > 0) {
        const totRow = leadSheet.getRow(leadTotalRowNum);
        totRow.getCell(2).value = 'PORTFOLIO TOTAL';
        totRow.getCell(3).value = `${opts.leases.length} Lease(s)`;
        totRow.getCell(9).value = formatDdMmYyyy(reportingDateIso);
        totRow.getCell(10).value = { formula: `SUM(J5:J${lastLeadDataRow})` } as any;
        totRow.getCell(11).value = { formula: `SUM(K5:K${lastLeadDataRow})` } as any;
        totRow.getCell(12).value = { formula: `SUM(L5:L${lastLeadDataRow})` } as any;
        totRow.getCell(13).value = { formula: `SUM(M5:M${lastLeadDataRow})` } as any;
        for (let c = 2; c <= 14; c++) {
            const cell = totRow.getCell(c);
            cell.font = { bold: true };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
        }
        [10, 11, 12, 13].forEach(c => { totRow.getCell(c).numFmt = DISC_NUM_FMT; });
        const consLinkCell = totRow.getCell(14);
        consLinkCell.value = {
            formula: `HYPERLINK("#'Consolidated Schedule'!A1","Open Consolidated")`,
            result: 'Open Consolidated',
        } as any;
        consLinkCell.font = { bold: true, color: { argb: 'FF2563EB' }, underline: true };
    }

    // Populate Consolidated Schedule sheet in chronological order starting at Row 6
    const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const sortedMonths = Array.from(consolidatedByMonth.keys()).sort();
    const buildSumRefFormula = (refs: Array<{ escapedTab: string; row: number }>, col: string) =>
        refs.map(r => `'${r.escapedTab}'!${col}${r.row}`).join('+');

    const CONS_START_ROW = 6;
    sortedMonths.forEach((mk, idx) => {
        const d = consolidatedByMonth.get(mk)!;
        const rNum = CONS_START_ROW + idx;
        let displayMonth = mk;
        const mMatch = mk.match(/^(\d{4})-(\d{2})$/);
        if (mMatch) {
            const mIdx = Number(mMatch[2]) - 1;
            displayMonth = `${monthNames[mIdx] || mMatch[2]}-${mMatch[1]}`;
        }
        const hasMonthTerm = d.termRefs.length > 0;
        const termNote = hasMonthTerm
            ? d.termRefs.map(t => {
                const gl = t.liab - t.rou - t.penalty;
                const glTxt = gl >= 0 ? `Cr Gain ${gl.toFixed(2)}` : `Dr Loss ${Math.abs(gl).toFixed(2)}`;
                return `TERMINATED: ${t.title} (Dr Liab ${t.liab.toFixed(2)} | Cr ROU ${t.rou.toFixed(2)}${t.penalty > 0 ? ` | Penalty ${t.penalty.toFixed(2)}` : ''} | ${glTxt})`;
            }).join('; ')
            : '';

        const rObj = consolidatedSheet.getRow(rNum);
        rObj.getCell(2).value = displayMonth; // B
        rObj.getCell(3).value = { formula: buildSumRefFormula(d.openRefs, 'D'), result: Number(d.opening.toFixed(2)) } as any; // C: Opening Liab
        rObj.getCell(4).value = d.nonTermRefs.length > 0
            ? ({ formula: buildSumRefFormula(d.nonTermRefs, 'E'), result: Number(d.payment.toFixed(2)) } as any)
            : 0; // D: Payment
        rObj.getCell(5).value = d.nonTermRefs.length > 0
            ? ({ formula: buildSumRefFormula(d.nonTermRefs, 'F'), result: Number(d.interest.toFixed(2)) } as any)
            : 0; // E: Interest
        rObj.getCell(6).value = d.nonTermRefs.length > 0
            ? ({ formula: buildSumRefFormula(d.nonTermRefs, 'G'), result: Number(d.principal.toFixed(2)) } as any)
            : 0; // F: Principal
        // G: Exact cross-sheet SUM of each active lease tab's Closing Liability (exact across Arrears, Day-0 Advance, Rent-Free & Same-Month Terminations!)
        rObj.getCell(7).value = {
            formula: buildSumRefFormula(d.closeRefs, 'H'),
            result: Number(d.closing.toFixed(2)),
        } as any;
        rObj.getCell(8).value = { formula: buildSumRefFormula(d.openRefs, 'I'), result: Number(d.openingRou.toFixed(2)) } as any; // H: Opening ROU
        rObj.getCell(9).value = d.nonTermRefs.length > 0
            ? ({ formula: buildSumRefFormula(d.nonTermRefs, 'J'), result: Number(d.depreciation.toFixed(2)) } as any)
            : 0; // I: Depreciation
        // J: Self-verifying horizontal formula (Opening ROU [- ROU Derec.] - Depreciation)
        rObj.getCell(10).value = {
            formula: hasAnyPortfolioTerm ? `H${rNum}-L${rNum}-I${rNum}` : `H${rNum}-I${rNum}`,
            result: Number(d.closingRou.toFixed(2)),
        } as any;

        const maxNumCol = hasAnyPortfolioTerm ? 12 : 10;
        if (hasAnyPortfolioTerm) {
            rObj.getCell(11).value = hasMonthTerm
                ? ({ formula: buildSumRefFormula(d.termRefs, 'D'), result: Number(d.liabDerec.toFixed(2)) } as any)
                : 0; // K: Liab Derec.
            rObj.getCell(12).value = hasMonthTerm
                ? ({ formula: buildSumRefFormula(d.termRefs, 'I'), result: Number(d.rouDerec.toFixed(2)) } as any)
                : 0; // L: ROU Derec.
            rObj.getCell(13).value = termNote; // M: Note
        }
        for (let c = 3; c <= maxNumCol; c++) {
            rObj.getCell(c).numFmt = ACCT_NUM_FMT;
        }
        if (hasMonthTerm) {
            for (let c = 2; c <= (hasAnyPortfolioTerm ? 13 : 10); c++) {
                const cell = rObj.getCell(c);
                cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEE2E2' } };
                cell.font = { bold: true, color: { argb: 'FF991B1B' } };
            }
        }
    });

    const lastConsDataRow = CONS_START_ROW + sortedMonths.length - 1;
    const consTotalRowNum = lastConsDataRow + 1;
    if (sortedMonths.length > 0) {
        const totRow = consolidatedSheet.getRow(consTotalRowNum);
        totRow.getCell(2).value = 'TOTAL';
        totRow.getCell(4).value = { formula: `SUM(D${CONS_START_ROW}:D${lastConsDataRow})` } as any;
        totRow.getCell(5).value = { formula: `SUM(E${CONS_START_ROW}:E${lastConsDataRow})` } as any;
        totRow.getCell(6).value = { formula: `SUM(F${CONS_START_ROW}:F${lastConsDataRow})` } as any;
        totRow.getCell(9).value = { formula: `SUM(I${CONS_START_ROW}:I${lastConsDataRow})` } as any;
        if (hasAnyPortfolioTerm) {
            totRow.getCell(11).value = { formula: `SUM(K${CONS_START_ROW}:K${lastConsDataRow})` } as any;
            totRow.getCell(12).value = { formula: `SUM(L${CONS_START_ROW}:L${lastConsDataRow})` } as any;
            totRow.getCell(13).value = 'Derecognition separated from cash principal & depreciation';
        }
        for (let c = 2; c <= (hasAnyPortfolioTerm ? 13 : 10); c++) {
            const cell = totRow.getCell(c);
            cell.font = { name: FONT_NAME, size: 10, bold: true };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
        }
        [4, 5, 6, 9, ...(hasAnyPortfolioTerm ? [11, 12] : [])].forEach(c => {
            totRow.getCell(c).numFmt = ACCT_NUM_FMT;
        });
    }
    const consCheckRowNum = consTotalRowNum + 1;
    if (sortedMonths.length > 0 && opts.leases.length > 0) {
        const chkRow = consolidatedSheet.getRow(consCheckRowNum);
        chkRow.getCell(2).value = 'Check vs. Lead Sheet';
        chkRow.getCell(5).value = { formula: `ROUND(E${consTotalRowNum}-'Lead Sheet'!L${leadTotalRowNum},2)`, result: 0 } as any;
        chkRow.getCell(9).value = { formula: `ROUND(I${consTotalRowNum}-'Lead Sheet'!M${leadTotalRowNum},2)`, result: 0 } as any;
        if (hasAnyPortfolioTerm) {
            chkRow.getCell(13).value = 'Total Interest (E) & Depreciation (I) must reconcile to Lead Sheet (= 0)';
        }
        for (let c = 2; c <= (hasAnyPortfolioTerm ? 13 : 10); c++) {
            chkRow.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
            chkRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
        }
        chkRow.getCell(5).numFmt = ACCT_NUM_FMT;
        chkRow.getCell(9).numFmt = ACCT_NUM_FMT;
        applyTableBorders(consolidatedSheet, 4, consCheckRowNum, 2, hasAnyPortfolioTerm ? 13 : 10, [consTotalRowNum]);
    }
    const consBackRowNum = consCheckRowNum + 2;
    const backCell = consolidatedSheet.getCell(`B${consBackRowNum}`);
    backCell.value = {
        formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
        result: 'Back to Lead Sheet',
    } as any;
    backCell.font = { name: FONT_NAME, size: 10, color: { argb: 'FF2563EB' }, underline: true };

    // ---------- Sheet N: Statutory Disclosures (Ind AS 116) — Crisp 5-Column (Col B..F) Executive Statutory Note ----------
    //   Single Source of Truth: Driven directly by generateReportingSnapshot (reporting.ts) + live cross-sheet Excel formulas!
    //   Wide 9-column breakdowns (Asset-Class ROU Roll-Forward & Lease-wise Breakdown) live cleanly on 'Breakdown Schedules'.
    const discSheet = workbook.addWorksheet('Disclosures (Ind AS 116)', {
        properties: { tabColor: { argb: 'FF312E81' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(discSheet, 'Disclosures');
    [3, 48, 22, 22, 24, 48].forEach((w, idx) => { discSheet.getColumn(idx + 1).width = w; });

    const discHeaders = [
        'Disclosure Line Item / Statutory Note',
        'Cumulative Amount (INR)',
        'Beginning Amount (INR)',
        'Current Period Amount (INR)',
        'Formula / Period Link Reference',
    ];
    discHeaders.forEach((h, idx) => {
        discSheet.getRow(4).getCell(idx + 2).value = h;
    });
    styleHeaderRow(discSheet, 4, 2, 6, 'FF312E81');

    const isAllPeriodsExplicit = opts.periodStartDate?.toUpperCase() === 'ALL';
    const periodStartIso = isAllPeriodsExplicit
        ? null
        : (opts.periodStartDate ? formatIsoDateUTC(parseIsoDateUTC(opts.periodStartDate)) : null);
    const periodStartDateObj = periodStartIso ? parseIsoDateUTC(periodStartIso) : null;
    const priorCutoffDateObj = periodStartDateObj
        ? new Date(periodStartDateObj.getTime() - 24 * 60 * 60 * 1000)
        : null;
    const priorCutoffIso = priorCutoffDateObj ? formatIsoDateUTC(priorCutoffDateObj) : null;
    const taxRatePct = safeNum(opts.taxRate ?? 25.0);
    const taxRateDec = taxRatePct / 100;

    // Call the exact same Reporting Engine used by Disclosures & Reports UI (100% 1:1 numerical parity)
    const mappedForReporting: LeaseForReporting[] = opts.leases.map((l, idx) => ({
        id: l.id || `LSE-${String(idx + 1).padStart(3, '0')}`,
        title: l.title || `Lease ${idx + 1}`,
        scope: l.scope || 'PROPERTY',
        status: l.status || 'ACTIVE',
        paymentFrequency: l.paymentFrequency || 'MONTHLY',
        termMonths: safeNum(l.termMonths),
        monthlyPayment: safeNum(l.monthlyPayment),
        discountRate: safeNum(l.discountRate),
        initialLiability: safeNum(l.initialLiability),
        initialROU: safeNum(l.initialROU),
        commencementDate: l.commencementDate,
        taxRate: l.taxRate != null ? safeNum(l.taxRate) : taxRatePct,
        isExempt: l.isExempt,
        exemptionType: l.exemptionType,
        variableLeaseExpenseForPeriod: l.variableLeaseExpenseForPeriod,
        subleaseIncomeForPeriod: l.subleaseIncomeForPeriod,
        impairmentForPeriod: l.impairmentForPeriod,
        modificationAdjustmentForPeriod: l.modificationAdjustmentForPeriod,
        terminationDate: l.terminationDate,
        terminationReason: l.terminationReason,
        terminationGainLoss: l.terminationGainLoss,
        modificationHistory: l.modificationHistory,
        schedule: Array.isArray(l.schedule) ? l.schedule : [],
    }));
    const repSnap = generateReportingSnapshot(
        reportingDateIso,
        mappedForReporting,
        isAllPeriodsExplicit ? '1900-01-01' : (periodStartIso || undefined)
    );
    const repCur = repSnap.summary;
    const repCum = repSnap.summary.comparative!.cumulative;
    const repBeg = isAllPeriodsExplicit ? null : repSnap.summary.comparative!.beginning;
    const hasBeg = repBeg != null;

    const rouClassSum = (s: typeof repCur | null, key: keyof typeof repCur.rouRollForwardByAssetClass[0]): number => {
        if (!s) return 0;
        return Number(
            s.rouRollForwardByAssetClass
                .reduce((acc, r) => acc + safeNum((r as any)[key]), 0)
                .toFixed(2)
        );
    };

    let discRowCursor = 5;
    const addDiscRow = (vals: { item?: any; cum?: any; beg?: any; cur?: any; ref?: any }) => {
        const r = discSheet.getRow(discRowCursor++);
        if (vals.item !== undefined) r.getCell(2).value = vals.item;
        if (vals.cum !== undefined) r.getCell(3).value = vals.cum;
        if (vals.beg !== undefined) r.getCell(4).value = vals.beg;
        if (vals.cur !== undefined) r.getCell(5).value = vals.cur;
        if (vals.ref !== undefined) r.getCell(6).value = vals.ref;
        return r;
    };
    const addSectionHeader = (title: string, note: string) => {
        const r = addDiscRow({ item: title, cum: '', beg: '', cur: '', ref: note });
        for (let c = 2; c <= 6; c++) {
            const cell = r.getCell(c);
            cell.font = { bold: true, color: { argb: 'FF1E1B4B' } };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFEEF2FF' } };
        }
        return r;
    };

    addDiscRow({
        item: 'Reporting Period Start',
        cum: 'Inception',
        beg: hasBeg ? 'Inception' : '—',
        cur: isAllPeriodsExplicit
            ? 'Inception'
            : (periodStartIso ? formatDdMmYyyy(periodStartIso) : 'Single Month'),
        ref: 'User selected reporting window',
    });
    addDiscRow({
        item: 'Reporting Date (As Of)',
        cum: formatDdMmYyyy(reportingDateIso),
        beg: priorCutoffIso ? formatDdMmYyyy(priorCutoffIso) : '—',
        cur: formatDdMmYyyy(reportingDateIso),
        ref: 'Ind AS 116 / Schedule III Balance Sheet Date',
    });
    const taxRateRow = addDiscRow({
        item: 'Applicable Tax Rate (Ind AS 12)',
        cum: taxRateDec,
        beg: { formula: 'C7', result: taxRateDec } as any,
        cur: { formula: 'C7', result: taxRateDec } as any,
        ref: 'Editable input cell C7 (updates DTA / DTL)',
    });
    ['C', 'D', 'E'].forEach(col => {
        discSheet.getCell(`${col}${taxRateRow.number}`).numFmt = '0.00%';
    });
    addDiscRow({});

    const compressRowsToSumRefs = (esc: string, col: string, excelRows: number[]): string[] => {
        if (excelRows.length === 0) return [];
        const sorted = [...excelRows].sort((a, b) => a - b);
        const ranges: string[] = [];
        let start = sorted[0];
        let prev = sorted[0];
        for (let i = 1; i < sorted.length; i++) {
            if (sorted[i] === prev + 1) {
                prev = sorted[i];
            } else {
                ranges.push(start === prev ? `'${esc}'!${col}${start}` : `SUM('${esc}'!${col}${start}:${col}${prev})`);
                start = sorted[i];
                prev = sorted[i];
            }
        }
        ranges.push(start === prev ? `'${esc}'!${col}${start}` : `SUM('${esc}'!${col}${start}:${col}${prev})`);
        return ranges;
    };

    // Build live cross-sheet cell references aligned 1:1 with reporting.ts semantics
    interface SnapshotLinkRefs {
        closeRouRefs: string[];
        closeLiabRefs: string[];
        intRefs: string[];
        depRefs: string[];
        payRefs: string[];
        shortTermExpRefs: string[];
        lowValueExpRefs: string[];
        day0AdvExcludedVal: number;
        addLiabRefs: string[];
        addRouRefs: string[];
        termLiabRefs: string[];
        termRouRefs: string[];
        year1Ranges: string[];
        year2Ranges: string[];
        year3Ranges: string[];
        year4Ranges: string[];
        year5Ranges: string[];
        year6PlusRanges: string[];
        futureIntRanges: string[];
        uncommencedRanges: string[];
        allFutureTerminated: boolean;
        anyFutureTerminated: boolean;
    }

    const collectLinkRefs = (asOfDate: Date | null): SnapshotLinkRefs => {
        const m: SnapshotLinkRefs = {
            closeRouRefs: [], closeLiabRefs: [],
            intRefs: [], depRefs: [], payRefs: [], shortTermExpRefs: [], lowValueExpRefs: [], day0AdvExcludedVal: 0,
            addLiabRefs: [], addRouRefs: [],
            termLiabRefs: [], termRouRefs: [],
            year1Ranges: [], year2Ranges: [], year3Ranges: [],
            year4Ranges: [], year5Ranges: [], year6PlusRanges: [],
            futureIntRanges: [], uncommencedRanges: [],
            allFutureTerminated: true, anyFutureTerminated: false,
        };
        if (!asOfDate) return m;

        opts.leases.forEach((lease, lIndex) => {
            const tabName = workbook.worksheets[2 + lIndex]?.name || `Lease ${lIndex + 1}`;
            const esc = tabName.replace(/'/g, "''");
            const sched = Array.isArray(lease.schedule) ? lease.schedule : [];
            const commD = lease.commencementDate ? parseIsoDateUTC(lease.commencementDate) : null;
            const isExempt = Boolean(lease.isExempt) || (sched.length > 0 && Boolean((sched[0] as any).isExemptExpense));

            if (commD != null && asOfDate < commD) {
                if (sched.length > 0) {
                    const payCol = isExempt ? 'D' : 'E';
                    m.uncommencedRanges.push(`SUM('${esc}'!${payCol}${SCHED_START_ROW}:${payCol}${sched.length + SCHED_START_ROW - 1})`);
                }
                return;
            }
            if (isExempt) {
                // Collect live Straight-Line Expense refs (Col E on exempt tab) for Short-Term / Low-Value P&L Disclosures
                const exRows: number[] = [];
                sched.forEach((r, idx) => {
                    const rd = r.date ? parseIsoDateUTC(r.date) : null;
                    if (rd && rd <= asOfDate) {
                        exRows.push(idx + SCHED_START_ROW);
                    }
                });
                const refs = compressRowsToSumRefs(esc, 'E', exRows);
                if (lease.exemptionType === 'LOW_VALUE') {
                    m.lowValueExpRefs.push(...refs);
                } else {
                    m.shortTermExpRefs.push(...refs);
                }
                return;
            }
            if (sched.length === 0) return;

            let asOfIdx = -1;
            const hasAllDates = sched.every(r => Boolean(r.date));
            if (hasAllDates) {
                for (let i = 0; i < sched.length; i++) {
                    if (parseIsoDateUTC(sched[i].date!) <= asOfDate) {
                        asOfIdx = i;
                    } else {
                        break;
                    }
                }
            } else if (commD) {
                const ppy = FREQ_MAP[lease.paymentFrequency || 'MONTHLY'] || 12;
                const elapsed = computeElapsedPeriods(commD, asOfDate, ppy);
                asOfIdx = elapsed > 0 ? Math.min(elapsed - 1, sched.length - 1) : -1;
            }

            m.addLiabRefs.push(`'${esc}'!D${SCHED_START_ROW}`);
            m.addRouRefs.push(`'${esc}'!I${SCHED_START_ROW}`);

            if (asOfIdx >= 0) {
                m.closeLiabRefs.push(`'${esc}'!H${asOfIdx + SCHED_START_ROW}`);
                m.closeRouRefs.push(`'${esc}'!K${asOfIdx + SCHED_START_ROW}`);
            } else {
                // Commenced on/before asOfDate, before first schedule row -> initial carrying balance
                m.closeLiabRefs.push(`'${esc}'!D${SCHED_START_ROW}`);
                m.closeRouRefs.push(`'${esc}'!I${SCHED_START_ROW}`);
            }

            const intRows: number[] = [];
            const depRows: number[] = [];
            const payRows: number[] = [];

            sched.forEach((r, idx) => {
                const rd = r.date ? parseIsoDateUTC(r.date) : null;
                if (!rd || rd > asOfDate) return;
                const xlRow = idx + SCHED_START_ROW;
                if (r.isTerminationRow) {
                    m.termLiabRefs.push(`'${esc}'!D${xlRow}`);
                    m.termRouRefs.push(`'${esc}'!I${xlRow}`);
                } else {
                    intRows.push(xlRow);
                    depRows.push(xlRow);
                    payRows.push(xlRow);
                    if (idx === 0) {
                        const isDay0Excl =
                            safeNum(r.payment) > 0 &&
                            Math.abs((safeNum(r.openingBalance) + safeNum(r.interest)) - safeNum(r.closingBalance)) < 0.5;
                        if (isDay0Excl) {
                            m.day0AdvExcludedVal += safeNum(r.payment);
                        }
                    }
                }
            });

            m.intRefs.push(...compressRowsToSumRefs(esc, 'F', intRows));
            m.depRefs.push(...compressRowsToSumRefs(esc, 'J', depRows));
            m.payRefs.push(...compressRowsToSumRefs(esc, 'E', payRows));

            const y1Rows: number[] = [], y2Rows: number[] = [], y3Rows: number[] = [];
            const y4Rows: number[] = [], y5Rows: number[] = [], y6Rows: number[] = [];
            const fIntRows: number[] = [];
            const startFuture = asOfIdx + 1;
            let leaseHitFutureTerm = false;

            for (let i = startFuture; i < sched.length; i++) {
                const r = sched[i];
                if (r.isTerminationRow) {
                    leaseHitFutureTerm = true;
                    m.anyFutureTerminated = true;
                    break;
                }
                const rd = r.date ? parseIsoDateUTC(r.date) : null;
                const monthsAhead = rd
                    ? ((rd.getUTCFullYear() - asOfDate.getUTCFullYear()) * 12 +
                        (rd.getUTCMonth() - asOfDate.getUTCMonth()) +
                        (rd.getUTCDate() > asOfDate.getUTCDate() ? 0.5 : 0))
                    : ((i - startFuture + 1) * (12 / (FREQ_MAP[lease.paymentFrequency || 'MONTHLY'] || 12)));
                const excelRowNum = i + SCHED_START_ROW;
                fIntRows.push(excelRowNum);
                if (monthsAhead <= 12) y1Rows.push(excelRowNum);
                else if (monthsAhead <= 24) y2Rows.push(excelRowNum);
                else if (monthsAhead <= 36) y3Rows.push(excelRowNum);
                else if (monthsAhead <= 48) y4Rows.push(excelRowNum);
                else if (monthsAhead <= 60) y5Rows.push(excelRowNum);
                else y6Rows.push(excelRowNum);
            }
            if (!leaseHitFutureTerm) m.allFutureTerminated = false;

            m.year1Ranges.push(...compressRowsToSumRefs(esc, 'E', y1Rows));
            m.year2Ranges.push(...compressRowsToSumRefs(esc, 'E', y2Rows));
            m.year3Ranges.push(...compressRowsToSumRefs(esc, 'E', y3Rows));
            m.year4Ranges.push(...compressRowsToSumRefs(esc, 'E', y4Rows));
            m.year5Ranges.push(...compressRowsToSumRefs(esc, 'E', y5Rows));
            m.year6PlusRanges.push(...compressRowsToSumRefs(esc, 'E', y6Rows));
            m.futureIntRanges.push(...compressRowsToSumRefs(esc, 'F', fIntRows));
        });

        return m;
    };

    const cumLinks = collectLinkRefs(reportingDate);
    const begLinks = collectLinkRefs(hasBeg ? priorCutoffDateObj : null);

    const sumFormula = (refs: string[], exactVal: number) =>
        refs.length > 0 && refs.length <= 200
            ? ({ formula: refs.join('+'), result: Number(exactVal.toFixed(2)) } as any)
            : Number(exactVal.toFixed(2));
    const curMovementCell = (rowNum: number, cumVal: number, begVal: number, fallbackCurVal: number) =>
        hasBeg
            ? ({ formula: `C${rowNum}-D${rowNum}`, result: Number((cumVal - begVal).toFixed(2)) } as any)
            : Number(fallbackCurVal.toFixed(2));

    const nonCurrencyDiscRows = new Set<number>();

    // 0. Portfolio Overview & Weighted Averages (Ind AS 116.59)
    addSectionHeader('0. Portfolio Overview & Weighted Averages', 'Ind AS 116.59');
    const ovCountsRow = addDiscRow({
        item: 'Recognised Leases (Active / Expired / Not Commenced / Exempt)',
        cum: `${repCum.activeLeases} Act / ${repCum.expiredLeases} Exp / ${repCum.notYetCommencedLeases} Unc / ${repCum.exemptLeases} Exm`,
        beg: hasBeg
            ? `${repBeg!.activeLeases} Act / ${repBeg!.expiredLeases} Exp / ${repBeg!.notYetCommencedLeases} Unc / ${repBeg!.exemptLeases} Exm`
            : '—',
        cur: `${repCur.activeLeases} Act / ${repCur.expiredLeases} Exp / ${repCur.notYetCommencedLeases} Unc / ${repCur.exemptLeases} Exm`,
        ref: `Total selected non-draft leases: ${repCur.totalLeases}`,
    });
    nonCurrencyDiscRows.add(ovCountsRow.number);

    const ovTermRow = addDiscRow({
        item: 'Weighted Average Remaining Lease Term (Years)',
        cum: repCum.weightedAverageRemainingTermYears,
        beg: hasBeg ? repBeg!.weightedAverageRemainingTermYears : 0,
        cur: repCur.weightedAverageRemainingTermYears,
        ref: 'Weighted by Closing Lease Liability (Ind AS 116.59)',
    });
    nonCurrencyDiscRows.add(ovTermRow.number);
    ['C', 'D', 'E'].forEach(col => { discSheet.getCell(`${col}${ovTermRow.number}`).numFmt = '0.00" yrs"'; });

    const ovIbrRow = addDiscRow({
        item: 'Weighted Average Discount Rate / IBR (% p.a.)',
        cum: repCum.weightedAverageDiscountRate / 100,
        beg: hasBeg ? repBeg!.weightedAverageDiscountRate / 100 : 0,
        cur: repCur.weightedAverageDiscountRate / 100,
        ref: 'Weighted by Closing Lease Liability (Ind AS 116.59)',
    });
    nonCurrencyDiscRows.add(ovIbrRow.number);
    ['C', 'D', 'E'].forEach(col => { discSheet.getCell(`${col}${ovIbrRow.number}`).numFmt = '0.00%'; });
    addDiscRow({});

    // 1. Balance Sheet Classification
    addSectionHeader('1. Balance Sheet Classification (As of Reporting Date)', 'Ind AS 116.47 / Schedule III');
    const bsRouRow = addDiscRow({
        item: 'Right-of-Use (ROU) Assets — Carrying Amount',
        cum: { formula: `'Lead Sheet'!J${leadTotalRowNum}`, result: repCum.totalClosingROU } as any,
        beg: hasBeg ? sumFormula(begLinks.closeRouRefs, repBeg!.totalClosingROU) : 0,
        ref: `Col C ='Lead Sheet'!J${leadTotalRowNum}; Col D = Prior Cut-off; Col E = Period Movement`,
    });
    discSheet.getCell(`E${bsRouRow.number}`).value = curMovementCell(
        bsRouRow.number, repCum.totalClosingROU, repBeg?.totalClosingROU ?? 0, repCur.totalClosingROU
    );

    const bsLiabRow = addDiscRow({
        item: 'Total Lease Liabilities — Carrying Amount',
        cum: { formula: `'Lead Sheet'!K${leadTotalRowNum}`, result: repCum.totalClosingLiability } as any,
        beg: hasBeg ? sumFormula(begLinks.closeLiabRefs, repBeg!.totalClosingLiability) : 0,
        ref: `Col C ='Lead Sheet'!K${leadTotalRowNum}; Col D = Prior Cut-off; Col E = Period Movement`,
    });
    discSheet.getCell(`E${bsLiabRow.number}`).value = curMovementCell(
        bsLiabRow.number, repCum.totalClosingLiability, repBeg?.totalClosingLiability ?? 0, repCur.totalClosingLiability
    );

    const bsCurRow = addDiscRow({
        item: '   Current Lease Liabilities (Due within 12 months)',
        cum: repCum.totalCurrentLeaseLiability,
        beg: repBeg?.totalCurrentLeaseLiability ?? 0,
        ref: 'Principal maturing ≤ 12m (per-lease clamped, Ind AS 1.69)',
    });
    discSheet.getCell(`E${bsCurRow.number}`).value = curMovementCell(
        bsCurRow.number, repCum.totalCurrentLeaseLiability, repBeg?.totalCurrentLeaseLiability ?? 0, repCur.totalCurrentLeaseLiability
    );

    const bsNonCurRow = addDiscRow({
        item: '   Non-Current Lease Liabilities (Due after 12 months)',
        cum: { formula: `MAX(0,C${bsLiabRow.number}-C${bsCurRow.number})`, result: repCum.totalNonCurrentLeaseLiability } as any,
        beg: hasBeg
            ? ({ formula: `MAX(0,D${bsLiabRow.number}-D${bsCurRow.number})`, result: repBeg!.totalNonCurrentLeaseLiability } as any)
            : 0,
        ref: 'Total Liability − Current Liability',
    });
    discSheet.getCell(`E${bsNonCurRow.number}`).value = curMovementCell(
        bsNonCurRow.number, repCum.totalNonCurrentLeaseLiability, repBeg?.totalNonCurrentLeaseLiability ?? 0, repCur.totalNonCurrentLeaseLiability
    );
    addDiscRow({});

    // 2. Statement of Profit & Loss
    addSectionHeader('2. Statement of Profit & Loss (Cumulative / Beginning / Current Period)', 'Ind AS 116.53(a)–(f), 46(a) / Ind AS 21');
    const pnlIntRow = addDiscRow({
        item: 'Interest Expense on Lease Liabilities',
        cum: sumFormula(cumLinks.intRefs, repCum.totalInterestForPeriod),
        beg: hasBeg ? sumFormula(begLinks.intRefs, repBeg!.totalInterestForPeriod) : 0,
        ref: 'SUM across lease tabs; Current Period E = C−D',
    });
    discSheet.getCell(`E${pnlIntRow.number}`).value = curMovementCell(
        pnlIntRow.number, repCum.totalInterestForPeriod, repBeg?.totalInterestForPeriod ?? 0, repCur.totalInterestForPeriod
    );

    const pnlDepRow = addDiscRow({
        item: 'Depreciation Expense on Right-of-Use Assets',
        cum: sumFormula(cumLinks.depRefs, repCum.totalDepreciationForPeriod),
        beg: hasBeg ? sumFormula(begLinks.depRefs, repBeg!.totalDepreciationForPeriod) : 0,
        ref: 'SUM across lease tabs; Current Period E = C−D',
    });
    discSheet.getCell(`E${pnlDepRow.number}`).value = curMovementCell(
        pnlDepRow.number, repCum.totalDepreciationForPeriod, repBeg?.totalDepreciationForPeriod ?? 0, repCur.totalDepreciationForPeriod
    );

    const hasAnyVal = (...vals: number[]) => vals.some(v => Math.abs(v) > 0.005);

    const pnlShortTermRow = hasAnyVal(repCum.totalShortTermLeaseExpense, repBeg?.totalShortTermLeaseExpense ?? 0, repCur.totalShortTermLeaseExpense)
        ? (() => {
            const r = addDiscRow({
                item: 'Expense relating to Short-Term Leases',
                cum: sumFormula(cumLinks.shortTermExpRefs, repCum.totalShortTermLeaseExpense),
                beg: hasBeg ? sumFormula(begLinks.shortTermExpRefs, repBeg!.totalShortTermLeaseExpense) : 0,
                ref: 'Ind AS 116.53(c) — Linked to Short-Term Exempt tab(s) Col E; E = C−D',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, repCum.totalShortTermLeaseExpense, repBeg?.totalShortTermLeaseExpense ?? 0, repCur.totalShortTermLeaseExpense
            );
            return r;
        })()
        : null;

    const pnlLowValueRow = hasAnyVal(repCum.totalLowValueLeaseExpense, repBeg?.totalLowValueLeaseExpense ?? 0, repCur.totalLowValueLeaseExpense)
        ? (() => {
            const r = addDiscRow({
                item: 'Expense relating to Low-Value Asset Leases',
                cum: sumFormula(cumLinks.lowValueExpRefs, repCum.totalLowValueLeaseExpense),
                beg: hasBeg ? sumFormula(begLinks.lowValueExpRefs, repBeg!.totalLowValueLeaseExpense) : 0,
                ref: 'Ind AS 116.53(d) — Linked to Low-Value Exempt tab(s) Col E; E = C−D',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, repCum.totalLowValueLeaseExpense, repBeg?.totalLowValueLeaseExpense ?? 0, repCur.totalLowValueLeaseExpense
            );
            return r;
        })()
        : null;

    const pnlVarRow = hasAnyVal(repCum.totalVariableLeaseExpense, repBeg?.totalVariableLeaseExpense ?? 0, repCur.totalVariableLeaseExpense)
        ? (() => {
            const r = addDiscRow({
                item: 'Variable Lease Payments (Not in Liability)',
                cum: repCum.totalVariableLeaseExpense,
                beg: repBeg?.totalVariableLeaseExpense ?? 0,
                ref: 'Ind AS 116.53(e)',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, repCum.totalVariableLeaseExpense, repBeg?.totalVariableLeaseExpense ?? 0, repCur.totalVariableLeaseExpense
            );
            return r;
        })()
        : null;

    if (hasAnyVal(repCum.totalSubleaseIncome, repBeg?.totalSubleaseIncome ?? 0, repCur.totalSubleaseIncome)) {
        const pnlSubleaseRow = addDiscRow({
            item: 'Income from Subleasing Right-of-Use Assets',
            cum: repCum.totalSubleaseIncome,
            beg: repBeg?.totalSubleaseIncome ?? 0,
            ref: 'Ind AS 116.53(f)',
        });
        discSheet.getCell(`E${pnlSubleaseRow.number}`).value = curMovementCell(
            pnlSubleaseRow.number, repCum.totalSubleaseIncome, repBeg?.totalSubleaseIncome ?? 0, repCur.totalSubleaseIncome
        );
    }

    const hasModActivity = hasAnyVal(
        repCum.totalGainLossOnModification, repBeg?.totalGainLossOnModification ?? 0, repCur.totalGainLossOnModification,
        repCum.liabilityReconciliation.modifications, repBeg?.liabilityReconciliation.modifications ?? 0, repCur.liabilityReconciliation.modifications,
        rouClassSum(repCum, 'modifications'), rouClassSum(repBeg, 'modifications'), rouClassSum(repCur, 'modifications')
    );
    const hasTermActivity = hasAnyVal(
        repCum.totalGainLossOnTermination, repBeg?.totalGainLossOnTermination ?? 0, repCur.totalGainLossOnTermination,
        repCum.liabilityReconciliation.terminationsDerecognized, repBeg?.liabilityReconciliation.terminationsDerecognized ?? 0, repCur.liabilityReconciliation.terminationsDerecognized,
        rouClassSum(repCum, 'derecognitions'), rouClassSum(repBeg, 'derecognitions'), rouClassSum(repCur, 'derecognitions')
    );
    const hasFxActivity = hasAnyVal(
        repCum.totalFxTranslationDifference, repBeg?.totalFxTranslationDifference ?? 0, repCur.totalFxTranslationDifference
    );

    const pnlModGainLossRow = hasModActivity
        ? (() => {
            const r = addDiscRow({
                item: 'Gain / (Loss) on Lease Modifications',
                cum: repCum.totalGainLossOnModification,
                beg: repBeg?.totalGainLossOnModification ?? 0,
                ref: 'Ind AS 116.46(a)–(b) — Current Period E = C−D',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, repCum.totalGainLossOnModification, repBeg?.totalGainLossOnModification ?? 0, repCur.totalGainLossOnModification
            );
            return r;
        })()
        : null;

    const pnlTermGainLossRow = hasTermActivity
        ? (() => {
            const r = addDiscRow({
                item: 'Gain / (Loss) on Early Lease Termination',
                cum: repCum.totalGainLossOnTermination,
                beg: repBeg?.totalGainLossOnTermination ?? 0,
                ref: 'Ind AS 116.46(a) — Derecognised Liability − ROU − Penalty',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, repCum.totalGainLossOnTermination, repBeg?.totalGainLossOnTermination ?? 0, repCur.totalGainLossOnTermination
            );
            return r;
        })()
        : null;

    if (hasFxActivity) {
        const pnlFxRow = addDiscRow({
            item: 'Foreign Exchange Gain / (Loss) on Lease Liabilities',
            cum: repCum.totalFxTranslationDifference,
            beg: repBeg?.totalFxTranslationDifference ?? 0,
            ref: 'Ind AS 21.28 — Current Period E = C−D',
        });
        discSheet.getCell(`E${pnlFxRow.number}`).value = curMovementCell(
            pnlFxRow.number, repCum.totalFxTranslationDifference, repBeg?.totalFxTranslationDifference ?? 0, repCur.totalFxTranslationDifference
        );
    }
    addDiscRow({});

    // 3. ROU Asset Roll-Forward
    addSectionHeader('3. Right-of-Use (ROU) Asset Roll-Forward', 'Ind AS 116.53(a), (h), (j)');
    const cumRouAdd = rouClassSum(repCum, 'additions');
    const begRouAdd = rouClassSum(repBeg, 'additions');
    const curRouAdd = rouClassSum(repCur, 'additions');
    const cumRouMod = rouClassSum(repCum, 'modifications');
    const begRouMod = rouClassSum(repBeg, 'modifications');
    const curRouMod = rouClassSum(repCur, 'modifications');
    const cumRouImp = rouClassSum(repCum, 'impairmentForPeriod');
    const begRouImp = rouClassSum(repBeg, 'impairmentForPeriod');
    const curRouImp = rouClassSum(repCur, 'impairmentForPeriod');
    const cumRouDerec = rouClassSum(repCum, 'derecognitions');
    const begRouDerec = rouClassSum(repBeg, 'derecognitions');
    const curRouDerec = rouClassSum(repCur, 'derecognitions');

    const rOpenRow = addDiscRow({
        item: 'Opening Carrying Amount (ROU)',
        cum: 0,
        beg: 0,
        cur: hasBeg ? 0 : rouClassSum(repCur, 'openingRou'),
        ref: hasBeg ? 'Col C/D = Inception (0); Col E = Beginning Closing ROU' : 'Opening ROU for Selected Period',
    });
    const rAddRow = addDiscRow({
        item: 'Add: Additions during the Period',
        cum: sumFormula(cumLinks.addRouRefs, cumRouAdd),
        beg: hasBeg ? sumFormula(begLinks.addRouRefs, begRouAdd) : 0,
        ref: 'Linked to lease initial ROU; Current Period E = C−D',
    });
    discSheet.getCell(`E${rAddRow.number}`).value = curMovementCell(rAddRow.number, cumRouAdd, begRouAdd, curRouAdd);

    const rModRow = addDiscRow({
        item: 'Add / (Less): Modifications & Remeasurements',
        cum: cumRouMod,
        beg: begRouMod,
        ref: 'Ind AS 116.39–46 ROU remeasurements; Current Period E = C−D',
    });
    discSheet.getCell(`E${rModRow.number}`).value = curMovementCell(rModRow.number, cumRouMod, begRouMod, curRouMod);

    const rDepRow = addDiscRow({
        item: 'Less: Depreciation Charge for the Period',
        cum: { formula: `C${pnlDepRow.number}`, result: repCum.totalDepreciationForPeriod } as any,
        beg: hasBeg ? ({ formula: `D${pnlDepRow.number}`, result: repBeg!.totalDepreciationForPeriod } as any) : 0,
        cur: { formula: `E${pnlDepRow.number}`, result: repCur.totalDepreciationForPeriod } as any,
        ref: `Linked to P&L Row ${pnlDepRow.number}`,
    });

    const rImpRow = addDiscRow({
        item: 'Less: Impairment Loss (Ind AS 36)',
        cum: cumRouImp,
        beg: begRouImp,
        ref: 'Ind AS 36 ROU Asset impairment',
    });
    discSheet.getCell(`E${rImpRow.number}`).value = curMovementCell(rImpRow.number, cumRouImp, begRouImp, curRouImp);

    const rTermRow = addDiscRow({
        item: 'Less: Derecognitions on Termination',
        cum: sumFormula(cumLinks.termRouRefs, cumRouDerec),
        beg: hasBeg ? sumFormula(begLinks.termRouRefs, begRouDerec) : 0,
        ref: 'Linked to termination row Opening ROU; Current Period E = C−D',
    });
    discSheet.getCell(`E${rTermRow.number}`).value = curMovementCell(rTermRow.number, cumRouDerec, begRouDerec, curRouDerec);

    const cumRClose = Number((cumRouAdd + cumRouMod - repCum.totalDepreciationForPeriod - cumRouImp - cumRouDerec).toFixed(2));
    const begRClose = hasBeg
        ? Number((begRouAdd + begRouMod - repBeg!.totalDepreciationForPeriod - begRouImp - begRouDerec).toFixed(2))
        : 0;
    const curRClose = Number(((hasBeg ? begRClose : rouClassSum(repCur, 'openingRou')) + curRouAdd + curRouMod - repCur.totalDepreciationForPeriod - curRouImp - curRouDerec).toFixed(2));
    const rCloseRow = addDiscRow({
        item: 'Closing Carrying Amount (ROU)',
        cum: { formula: `C${rOpenRow.number}+C${rAddRow.number}+C${rModRow.number}-C${rDepRow.number}-C${rImpRow.number}-C${rTermRow.number}`, result: cumRClose } as any,
        beg: hasBeg
            ? ({ formula: `D${rOpenRow.number}+D${rAddRow.number}+D${rModRow.number}-D${rDepRow.number}-D${rImpRow.number}-D${rTermRow.number}`, result: begRClose } as any)
            : 0,
        cur: { formula: `E${rOpenRow.number}+E${rAddRow.number}+E${rModRow.number}-E${rDepRow.number}-E${rImpRow.number}-E${rTermRow.number}`, result: curRClose } as any,
        ref: 'Opening + Additions + Mods − Dep − Impairment − Derecognitions',
    });
    rCloseRow.font = { bold: true };
    if (hasBeg) {
        discSheet.getCell(`E${rOpenRow.number}`).value = { formula: `D${rCloseRow.number}`, result: begRClose } as any;
    }

    const rCheckRow = addDiscRow({
        item: 'ROU Reconciliation Check (vs. Balance Sheet)',
        cum: { formula: `ROUND(C${rCloseRow.number}-C${bsRouRow.number},2)`, result: Number((cumRClose - repCum.totalClosingROU).toFixed(2)) } as any,
        beg: hasBeg
            ? ({ formula: `ROUND(D${rCloseRow.number}-D${bsRouRow.number},2)`, result: Number((begRClose - repBeg!.totalClosingROU).toFixed(2)) } as any)
            : 0,
        cur: { formula: `ROUND(E${rCloseRow.number}-C${bsRouRow.number},2)`, result: Number((curRClose - repCum.totalClosingROU).toFixed(2)) } as any,
        ref: 'Should be 0.00 across all columns',
    });
    for (let c = 2; c <= 6; c++) rCheckRow.getCell(c).font = { italic: true, color: { argb: 'FF047857' } };
    addDiscRow({});

    // 4. Lease Liability Movement Reconciliation
    addSectionHeader('4. Lease Liability Movement Reconciliation', 'Ind AS 7.44A');
    const cumLR = repCum.liabilityReconciliation;
    const begLR = repBeg?.liabilityReconciliation;
    const curLR = repCur.liabilityReconciliation;

    const lOpenRow = addDiscRow({
        item: 'Opening Lease Liability',
        cum: 0,
        beg: 0,
        cur: hasBeg ? 0 : curLR.openingLiability,
        ref: hasBeg ? 'Col C/D = Inception (0); Col E = Beginning Closing Liability' : 'Opening Liability for Selected Period',
    });
    const lAddRow = addDiscRow({
        item: 'Add: Additions during the Period',
        cum: sumFormula(cumLinks.addLiabRefs, cumLR.additions),
        beg: hasBeg ? sumFormula(begLinks.addLiabRefs, begLR!.additions) : 0,
        ref: 'Linked to lease initial Liability; Current Period E = C−D',
    });
    discSheet.getCell(`E${lAddRow.number}`).value = curMovementCell(lAddRow.number, cumLR.additions, begLR?.additions ?? 0, curLR.additions);

    const lModRow = addDiscRow({
        item: 'Add / (Less): Lease Modifications & Remeasurements',
        cum: cumLR.modifications,
        beg: begLR?.modifications ?? 0,
        ref: 'Ind AS 116.39–46 liability remeasurements; Current Period E = C−D',
    });
    discSheet.getCell(`E${lModRow.number}`).value = curMovementCell(lModRow.number, cumLR.modifications, begLR?.modifications ?? 0, curLR.modifications);

    const lFxRow = addDiscRow({
        item: 'Add / (Less): Foreign Exchange Translation (Ind AS 21)',
        cum: cumLR.fxTranslationDifference,
        beg: begLR?.fxTranslationDifference ?? 0,
        ref: 'Separate FX translation movement; Current Period E = C−D',
    });
    discSheet.getCell(`E${lFxRow.number}`).value = curMovementCell(lFxRow.number, cumLR.fxTranslationDifference, begLR?.fxTranslationDifference ?? 0, curLR.fxTranslationDifference);

    const lIntRow = addDiscRow({
        item: 'Add: Interest Accretion',
        cum: { formula: `C${pnlIntRow.number}`, result: cumLR.interestAccretion } as any,
        beg: hasBeg ? ({ formula: `D${pnlIntRow.number}`, result: begLR!.interestAccretion } as any) : 0,
        cur: { formula: `E${pnlIntRow.number}`, result: curLR.interestAccretion } as any,
        ref: `Linked to P&L Row ${pnlIntRow.number}`,
    });

    const buildLiabPayCell = (links: SnapshotLinkRefs, exactVal: number) => {
        if (links.payRefs.length > 0 && links.payRefs.length <= 200) {
            return {
                formula: links.day0AdvExcludedVal > 0
                    ? `${links.payRefs.join('+')}-${Number(links.day0AdvExcludedVal.toFixed(4))}`
                    : links.payRefs.join('+'),
                result: Number(exactVal.toFixed(2)),
            } as any;
        }
        return Number(exactVal.toFixed(2));
    };
    const lPayRow = addDiscRow({
        item: 'Less: Cash Payments (Liability Reduction)',
        cum: buildLiabPayCell(cumLinks, cumLR.cashPayments),
        beg: hasBeg ? buildLiabPayCell(begLinks, begLR!.cashPayments) : 0,
        ref: 'Linked to lease tabs (excl. Day-0 advance & term. penalty); E = C−D',
    });
    discSheet.getCell(`E${lPayRow.number}`).value = curMovementCell(lPayRow.number, cumLR.cashPayments, begLR?.cashPayments ?? 0, curLR.cashPayments);

    const lTermRow = addDiscRow({
        item: 'Less: Derecognitions on Termination',
        cum: sumFormula(cumLinks.termLiabRefs, cumLR.terminationsDerecognized),
        beg: hasBeg ? sumFormula(begLinks.termLiabRefs, begLR!.terminationsDerecognized) : 0,
        ref: 'Linked to termination row Opening Liability; Current Period E = C−D',
    });
    discSheet.getCell(`E${lTermRow.number}`).value = curMovementCell(lTermRow.number, cumLR.terminationsDerecognized, begLR?.terminationsDerecognized ?? 0, curLR.terminationsDerecognized);

    const cumLClose = Number((cumLR.additions + cumLR.modifications + cumLR.fxTranslationDifference + cumLR.interestAccretion - cumLR.cashPayments - cumLR.terminationsDerecognized).toFixed(2));
    const begLClose = hasBeg
        ? Number((begLR!.additions + begLR!.modifications + begLR!.fxTranslationDifference + begLR!.interestAccretion - begLR!.cashPayments - begLR!.terminationsDerecognized).toFixed(2))
        : 0;
    const curLClose = Number(((hasBeg ? begLClose : curLR.openingLiability) + curLR.additions + curLR.modifications + curLR.fxTranslationDifference + curLR.interestAccretion - curLR.cashPayments - curLR.terminationsDerecognized).toFixed(2));
    const lCloseRow = addDiscRow({
        item: 'Closing Lease Liability (Computed)',
        cum: { formula: `C${lOpenRow.number}+C${lAddRow.number}+C${lModRow.number}+C${lFxRow.number}+C${lIntRow.number}-C${lPayRow.number}-C${lTermRow.number}`, result: cumLClose } as any,
        beg: hasBeg
            ? ({ formula: `D${lOpenRow.number}+D${lAddRow.number}+D${lModRow.number}+D${lFxRow.number}+D${lIntRow.number}-D${lPayRow.number}-D${lTermRow.number}`, result: begLClose } as any)
            : 0,
        cur: { formula: `E${lOpenRow.number}+E${lAddRow.number}+E${lModRow.number}+E${lFxRow.number}+E${lIntRow.number}-E${lPayRow.number}-E${lTermRow.number}`, result: curLClose } as any,
        ref: 'Opening + Additions + Mods + FX + Int − Payments − Terminations',
    });
    lCloseRow.font = { bold: true };
    if (hasBeg) {
        discSheet.getCell(`E${lOpenRow.number}`).value = { formula: `D${lCloseRow.number}`, result: begLClose } as any;
    }

    const lCheckRow = addDiscRow({
        item: 'Liability Reconciliation Check (vs. Balance Sheet)',
        cum: { formula: `ROUND(C${lCloseRow.number}-C${bsLiabRow.number},2)`, result: Number((cumLClose - repCum.totalClosingLiability).toFixed(2)) } as any,
        beg: hasBeg
            ? ({ formula: `ROUND(D${lCloseRow.number}-D${bsLiabRow.number},2)`, result: Number((begLClose - repBeg!.totalClosingLiability).toFixed(2)) } as any)
            : 0,
        cur: { formula: `ROUND(E${lCloseRow.number}-C${bsLiabRow.number},2)`, result: Number((curLClose - repCum.totalClosingLiability).toFixed(2)) } as any,
        ref: 'Should be 0.00 across all columns',
    });
    for (let c = 2; c <= 6; c++) lCheckRow.getCell(c).font = { italic: true, color: { argb: 'FF047857' } };

    const cumTermPen = repCum.terminationsSummary.penaltyPaid;
    const begTermPen = repBeg?.terminationsSummary.penaltyPaid ?? 0;
    const curTermPen = repCur.terminationsSummary.penaltyPaid;
    let lTermPenMemoRowNum: number | null = null;
    if (cumTermPen > 0 || begTermPen > 0) {
        const memoRow = addDiscRow({
            item: 'Memo: Early Termination Settlement / Penalty Paid',
            cum: cumTermPen,
            beg: begTermPen,
            ref: 'Separate cash settlement (netted in P&L Gain/Loss on Termination)',
        });
        discSheet.getCell(`E${memoRow.number}`).value = curMovementCell(memoRow.number, cumTermPen, begTermPen, curTermPen);
        lTermPenMemoRowNum = memoRow.number;
    }

    if (pnlTermGainLossRow && (cumLinks.termLiabRefs.length > 0 || cumLinks.termRouRefs.length > 0)) {
        const glFormulaC = lTermPenMemoRowNum != null
            ? `C${lTermRow.number}-C${rTermRow.number}-C${lTermPenMemoRowNum}`
            : `C${lTermRow.number}-C${rTermRow.number}`;
        const glFormulaD = lTermPenMemoRowNum != null
            ? `D${lTermRow.number}-D${rTermRow.number}-D${lTermPenMemoRowNum}`
            : `D${lTermRow.number}-D${rTermRow.number}`;
        discSheet.getCell(`C${pnlTermGainLossRow.number}`).value = { formula: glFormulaC, result: repCum.totalGainLossOnTermination } as any;
        if (hasBeg) {
            discSheet.getCell(`D${pnlTermGainLossRow.number}`).value = { formula: glFormulaD, result: repBeg!.totalGainLossOnTermination } as any;
            discSheet.getCell(`E${pnlTermGainLossRow.number}`).value = curMovementCell(
                pnlTermGainLossRow.number, repCum.totalGainLossOnTermination, repBeg!.totalGainLossOnTermination, repCur.totalGainLossOnTermination
            );
        }
        discSheet.getCell(`F${pnlTermGainLossRow.number}`).value = `=${glFormulaC} (Live Ind AS 116.46(a) formula); E = C−D`;
    }
    addDiscRow({});

    // Section 4B: Separate Event Summary (Only rendered for active events to eliminate empty clutter)
    if (hasModActivity || hasTermActivity || hasFxActivity) {
        addSectionHeader('4B. Separate Summary: Modifications, Terminations & FX Impact', 'Ind AS 116.39–46 / Ind AS 21');
        const link3Cols = (item: string, targetRow: number, cumV: number, begV: number, curV: number, refTxt: string) => {
            addDiscRow({
                item,
                cum: { formula: `C${targetRow}`, result: Number(cumV.toFixed(2)) } as any,
                beg: hasBeg ? ({ formula: `D${targetRow}`, result: Number(begV.toFixed(2)) } as any) : 0,
                cur: { formula: `E${targetRow}`, result: Number(curV.toFixed(2)) } as any,
                ref: refTxt,
            });
        };
        if (hasModActivity) {
            link3Cols('Modifications — Lease Liability Adjustment', lModRow.number, cumLR.modifications, begLR?.modifications ?? 0, curLR.modifications, `Linked to Liability Recon Row ${lModRow.number}`);
            link3Cols('Modifications — ROU Asset Adjustment', rModRow.number, cumRouMod, begRouMod, curRouMod, `Linked to ROU Roll-Forward Row ${rModRow.number}`);
            if (pnlModGainLossRow) {
                link3Cols('Modifications — Net Gain / (Loss) in P&L', pnlModGainLossRow.number, repCum.totalGainLossOnModification, repBeg?.totalGainLossOnModification ?? 0, repCur.totalGainLossOnModification, `Linked to P&L Row ${pnlModGainLossRow.number}`);
            }
        }
        if (hasTermActivity) {
            link3Cols('Terminations — Lease Liability Derecognised', lTermRow.number, cumLR.terminationsDerecognized, begLR?.terminationsDerecognized ?? 0, curLR.terminationsDerecognized, `Linked to Liability Recon Row ${lTermRow.number}`);
            link3Cols('Terminations — ROU Asset Derecognised', rTermRow.number, cumRouDerec, begRouDerec, curRouDerec, `Linked to ROU Roll-Forward Row ${rTermRow.number}`);
            if (pnlTermGainLossRow) {
                link3Cols(
                    'Terminations — Net Gain / (Loss) in P&L',
                    pnlTermGainLossRow.number,
                    repCum.totalGainLossOnTermination,
                    repBeg?.totalGainLossOnTermination ?? 0,
                    repCur.totalGainLossOnTermination,
                    `Linked to P&L Row ${pnlTermGainLossRow.number}`,
                );
            }
        }
        if (hasFxActivity) {
            link3Cols('Foreign Exchange — Lease Liability Translation Difference', lFxRow.number, cumLR.fxTranslationDifference, begLR?.fxTranslationDifference ?? 0, curLR.fxTranslationDifference, `Linked to Liability Recon Row ${lFxRow.number}`);
            addDiscRow({
                item: 'Foreign Exchange — ROU Asset Translation Impact',
                cum: 0, beg: 0, cur: 0,
                ref: 'Non-monetary asset held at historical commencement rate (Ind AS 21.23(b))',
            });
        }
        addDiscRow({});
    }

    // Section 5: Cash Flow Disclosures (Ind AS 116.53(g) / Ind AS 7)
    addSectionHeader('5. Cash Flow Disclosures (Financing & Operating)', 'Ind AS 116.53(g) / Ind AS 7');
    const cumCF = repCum.cashFlowDisclosure;
    const begCF = repBeg?.cashFlowDisclosure;
    const curCF = repCur.cashFlowDisclosure;

    const cfPrinRow = addDiscRow({
        item: 'Principal Paid — Financing Activities (Ind AS 7)',
        cum: cumCF.principalPaidFinancing,
        beg: begCF?.principalPaidFinancing ?? 0,
        ref: 'Cash principal portion of lease payments; E = C−D',
    });
    discSheet.getCell(`E${cfPrinRow.number}`).value = curMovementCell(
        cfPrinRow.number, cumCF.principalPaidFinancing, begCF?.principalPaidFinancing ?? 0, curCF.principalPaidFinancing
    );

    addDiscRow({
        item: 'Interest Paid — Financing Activities (Ind AS 7.33)',
        cum: { formula: `C${pnlIntRow.number}`, result: cumCF.interestPaidFinancing } as any,
        beg: hasBeg ? ({ formula: `D${pnlIntRow.number}`, result: begCF!.interestPaidFinancing } as any) : 0,
        cur: { formula: `E${pnlIntRow.number}`, result: curCF.interestPaidFinancing } as any,
        ref: `Linked to P&L Interest Expense Row ${pnlIntRow.number}`,
    });

    const cfPenRow = hasAnyVal(cumCF.terminationPenaltyPaid ?? 0, begCF?.terminationPenaltyPaid ?? 0, curCF.terminationPenaltyPaid ?? 0)
        ? (() => {
            const r = addDiscRow({
                item: 'Early Termination Settlement Penalty Paid',
                cum: cumCF.terminationPenaltyPaid ?? 0,
                beg: begCF?.terminationPenaltyPaid ?? 0,
                ref: 'Early exit cash settlement',
            });
            discSheet.getCell(`E${r.number}`).value = curMovementCell(
                r.number, cumCF.terminationPenaltyPaid ?? 0, begCF?.terminationPenaltyPaid ?? 0, curCF.terminationPenaltyPaid ?? 0
            );
            return r;
        })()
        : null;

    const cfExemptRow = (pnlShortTermRow != null || pnlLowValueRow != null || hasAnyVal(cumCF.shortTermAndLowValueOperating, begCF?.shortTermAndLowValueOperating ?? 0, curCF.shortTermAndLowValueOperating))
        ? (() => {
            const buildExF = (col: string) => {
                const parts: string[] = [];
                if (pnlShortTermRow) parts.push(`${col}${pnlShortTermRow.number}`);
                if (pnlLowValueRow) parts.push(`${col}${pnlLowValueRow.number}`);
                return parts.length > 0 ? parts.join('+') : null;
            };
            const fC = buildExF('C');
            const fD = buildExF('D');
            const fE = buildExF('E');
            return addDiscRow({
                item: 'Short-Term & Low-Value Lease Payments — Operating (53(c)-(d))',
                cum: fC ? ({ formula: fC, result: cumCF.shortTermAndLowValueOperating } as any) : cumCF.shortTermAndLowValueOperating,
                beg: hasBeg ? (fD ? ({ formula: fD, result: begCF!.shortTermAndLowValueOperating } as any) : begCF!.shortTermAndLowValueOperating) : 0,
                cur: fE ? ({ formula: fE, result: curCF.shortTermAndLowValueOperating } as any) : curCF.shortTermAndLowValueOperating,
                ref: 'Linked to P&L Short-Term & Low-Value Expense rows',
            });
        })()
        : null;

    const cfVarRow = pnlVarRow != null
        ? addDiscRow({
            item: 'Variable Lease Payments — Operating (53(e))',
            cum: { formula: `C${pnlVarRow.number}`, result: cumCF.variableLeasePaymentsOperating } as any,
            beg: hasBeg ? ({ formula: `D${pnlVarRow.number}`, result: begCF!.variableLeasePaymentsOperating } as any) : 0,
            cur: { formula: `E${pnlVarRow.number}`, result: curCF.variableLeasePaymentsOperating } as any,
            ref: `Linked to P&L Row ${pnlVarRow.number}`,
        })
        : null;

    const buildCfTotalCell = (col: string, payRefs: string[], exactVal: number) => {
        if (payRefs.length === 0 || payRefs.length > 200) return Number(exactVal.toFixed(2));
        const terms = [...payRefs];
        if (cfPenRow) terms.push(`${col}${cfPenRow.number}`);
        if (cfExemptRow) terms.push(`${col}${cfExemptRow.number}`);
        if (cfVarRow) terms.push(`${col}${cfVarRow.number}`);
        return { formula: terms.join('+'), result: Number(exactVal.toFixed(2)) } as any;
    };

    const cfTotalRow = addDiscRow({
        item: 'Total Cash Outflow for Leases (Ind AS 116.53(g))',
        cum: buildCfTotalCell('C', cumLinks.payRefs, cumCF.totalCashOutflowForLeases),
        beg: hasBeg ? buildCfTotalCell('D', begLinks.payRefs, begCF!.totalCashOutflowForLeases) : 0,
        ref: 'Scheduled lease cash payments (incl. Day-0) + Penalty + Exempt + Variable',
    });
    discSheet.getCell(`E${cfTotalRow.number}`).value = curMovementCell(
        cfTotalRow.number, cumCF.totalCashOutflowForLeases, begCF?.totalCashOutflowForLeases ?? 0, curCF.totalCashOutflowForLeases
    );
    cfTotalRow.font = { bold: true };
    addDiscRow({});

    // Section 6: Undiscounted Maturity Analysis (Schedule III 3-Bucket + Year 1..6+)
    addSectionHeader('6. Undiscounted Maturity Analysis (Recognized Leases Only)', 'Ind AS 116.58 / Schedule III');
    const cumMat = repCum.totalMaturityAnalysis;
    const begMat = repBeg?.totalMaturityAnalysis;
    const curMat = repCur.totalMaturityAnalysis;

    const addMatRow = (label: string, cumRanges: string[], cumV: number, begRanges: string[], begV: number, curV: number) => {
        const r = addDiscRow({
            item: label,
            cum: sumFormula(cumRanges, cumV),
            beg: hasBeg ? sumFormula(begRanges, begV) : 0,
            ref: 'Col C = As of Reporting Date; Col D = Prior Cut-off; Col E = Movement',
        });
        discSheet.getCell(`E${r.number}`).value = curMovementCell(r.number, cumV, begV, curV);
        return r;
    };
    const mY1 = addMatRow('Year 1 — Not later than 1 year', cumLinks.year1Ranges, cumMat.year1, begLinks.year1Ranges, begMat?.year1 ?? 0, curMat.year1);
    const mY2 = addMatRow('Year 2 (12–24 months)', cumLinks.year2Ranges, cumMat.year2, begLinks.year2Ranges, begMat?.year2 ?? 0, curMat.year2);
    addMatRow('Year 3 (24–36 months)', cumLinks.year3Ranges, cumMat.year3, begLinks.year3Ranges, begMat?.year3 ?? 0, curMat.year3);
    addMatRow('Year 4 (36–48 months)', cumLinks.year4Ranges, cumMat.year4, begLinks.year4Ranges, begMat?.year4 ?? 0, curMat.year4);
    const mY5 = addMatRow('Year 5 (48–60 months)', cumLinks.year5Ranges, cumMat.year5, begLinks.year5Ranges, begMat?.year5 ?? 0, curMat.year5);
    const mY6 = addMatRow('Later than 5 years (Year 6+)', cumLinks.year6PlusRanges, cumMat.year6Plus, begLinks.year6PlusRanges, begMat?.year6Plus ?? 0, curMat.year6Plus);

    // Schedule III 3-Bucket Memo Summary (live formulas referencing Year 1..6+)
    const m1to5 = addDiscRow({
        item: '   Memo — Later than 1 year and not later than 5 years (Y2–Y5)',
        cum: { formula: `SUM(C${mY2.number}:C${mY5.number})`, result: cumMat.oneToFiveYears } as any,
        beg: hasBeg ? ({ formula: `SUM(D${mY2.number}:D${mY5.number})`, result: begMat!.oneToFiveYears } as any) : 0,
        ref: `Schedule III 1–5 Year Bucket = SUM(Rows ${mY2.number}:${mY5.number})`,
    });
    discSheet.getCell(`E${m1to5.number}`).value = curMovementCell(m1to5.number, cumMat.oneToFiveYears, begMat?.oneToFiveYears ?? 0, curMat.oneToFiveYears);
    for (let c = 2; c <= 6; c++) m1to5.getCell(c).font = { italic: true, color: { argb: 'FF475569' } };

    const mTot = addDiscRow({
        item: 'Total Undiscounted Lease Payments',
        cum: { formula: `SUM(C${mY1.number}:C${mY6.number})`, result: cumMat.totalUndiscountedLeasePayments } as any,
        beg: hasBeg ? ({ formula: `SUM(D${mY1.number}:D${mY6.number})`, result: begMat!.totalUndiscountedLeasePayments } as any) : 0,
        ref: 'Sum of Year 1 through Year 6+; Col E = C−D',
    });
    discSheet.getCell(`E${mTot.number}`).value = curMovementCell(
        mTot.number, cumMat.totalUndiscountedLeasePayments, begMat?.totalUndiscountedLeasePayments ?? 0, curMat.totalUndiscountedLeasePayments
    );
    mTot.font = { bold: true };

    const mFfc = addDiscRow({
        item: 'Less: Future Finance Charges',
        cum: !cumLinks.anyFutureTerminated
            ? ({ formula: `MAX(0,C${mTot.number}-C${bsLiabRow.number})`, result: cumMat.lessFutureFinanceCharges } as any)
            : (cumLinks.allFutureTerminated && cumLinks.futureIntRanges.length > 0
                ? sumFormula(cumLinks.futureIntRanges, cumMat.lessFutureFinanceCharges)
                : cumMat.lessFutureFinanceCharges),
        beg: hasBeg
            ? (!begLinks.anyFutureTerminated
                ? ({ formula: `MAX(0,D${mTot.number}-D${bsLiabRow.number})`, result: begMat!.lessFutureFinanceCharges } as any)
                : (begLinks.allFutureTerminated && begLinks.futureIntRanges.length > 0
                    ? sumFormula(begLinks.futureIntRanges, begMat!.lessFutureFinanceCharges)
                    : begMat!.lessFutureFinanceCharges))
            : 0,
        ref: 'Future interest on remaining scheduled periods; Col E = C−D',
    });
    discSheet.getCell(`E${mFfc.number}`).value = curMovementCell(
        mFfc.number, cumMat.lessFutureFinanceCharges, begMat?.lessFutureFinanceCharges ?? 0, curMat.lessFutureFinanceCharges
    );

    const mPv = addDiscRow({
        item: 'Present Value of Lease Liability',
        cum: { formula: `C${bsLiabRow.number}`, result: cumMat.presentValueOfLeaseLiability } as any,
        beg: hasBeg ? ({ formula: `D${bsLiabRow.number}`, result: begMat!.presentValueOfLeaseLiability } as any) : 0,
        ref: `Linked to Balance Sheet Row ${bsLiabRow.number}`,
    });
    discSheet.getCell(`E${mPv.number}`).value = curMovementCell(
        mPv.number, cumMat.presentValueOfLeaseLiability, begMat?.presentValueOfLeaseLiability ?? 0, curMat.presentValueOfLeaseLiability
    );
    mPv.font = { bold: true };
    addDiscRow({});

    // Section 6B: Uncommenced Lease Commitments (shown only when uncommenced leases exist)
    if (hasAnyVal(repCum.totalUncommencedLeaseCommitments, repBeg?.totalUncommencedLeaseCommitments ?? 0, repCur.totalUncommencedLeaseCommitments)) {
        addSectionHeader('6B. Uncommenced Lease Commitments (Off-Balance Sheet)', 'Ind AS 116.59(b)(iv)');
        const uncommRow = addDiscRow({
            item: 'Undiscounted Future Payments — Leases Not Yet Commenced',
            cum: sumFormula(cumLinks.uncommencedRanges, repCum.totalUncommencedLeaseCommitments),
            beg: hasBeg ? sumFormula(begLinks.uncommencedRanges, repBeg!.totalUncommencedLeaseCommitments) : 0,
            ref: 'Uncommenced leases excluded from Balance Sheet & Maturity Analysis',
        });
        discSheet.getCell(`E${uncommRow.number}`).value = curMovementCell(
            uncommRow.number, repCum.totalUncommencedLeaseCommitments, repBeg?.totalUncommencedLeaseCommitments ?? 0, repCur.totalUncommencedLeaseCommitments
        );
        addDiscRow({});
    }

    // Section 7: Deferred Tax Disclosures (Ind AS 12 / IAS 12)
    addSectionHeader('7. Deferred Tax Disclosures (Single Transaction Amendment)', 'Ind AS 12 / IAS 12');
    const dtA = addDiscRow({
        item: 'Gross Deferred Tax Asset (Closing Liab × Tax Rate)',
        cum: { formula: `C${bsLiabRow.number}*C${taxRateRow.number}`, result: repCum.totalDeferredTaxAsset } as any,
        beg: hasBeg ? ({ formula: `D${bsLiabRow.number}*D${taxRateRow.number}`, result: repBeg!.totalDeferredTaxAsset } as any) : 0,
        ref: 'Col C/D = Liab × Tax Rate; Col E = Period DTA Movement (C−D)',
    });
    discSheet.getCell(`E${dtA.number}`).value = curMovementCell(
        dtA.number, repCum.totalDeferredTaxAsset, repBeg?.totalDeferredTaxAsset ?? 0, repCur.totalDeferredTaxAsset
    );

    const dtL = addDiscRow({
        item: 'Gross Deferred Tax Liability (Closing ROU × Tax Rate)',
        cum: { formula: `C${bsRouRow.number}*C${taxRateRow.number}`, result: repCum.totalDeferredTaxLiability } as any,
        beg: hasBeg ? ({ formula: `D${bsRouRow.number}*D${taxRateRow.number}`, result: repBeg!.totalDeferredTaxLiability } as any) : 0,
        ref: 'Col C/D = ROU × Tax Rate; Col E = Period DTL Movement (C−D)',
    });
    discSheet.getCell(`E${dtL.number}`).value = curMovementCell(
        dtL.number, repCum.totalDeferredTaxLiability, repBeg?.totalDeferredTaxLiability ?? 0, repCur.totalDeferredTaxLiability
    );

    const dtNet = addDiscRow({
        item: 'Net Deferred Tax Asset / (Liability) & Period Movement',
        cum: { formula: `C${dtA.number}-C${dtL.number}`, result: repCum.netDeferredTax } as any,
        beg: hasBeg ? ({ formula: `D${dtA.number}-D${dtL.number}`, result: repBeg!.netDeferredTax } as any) : 0,
        ref: 'Col C/D = Gross DTA − Gross DTL; Col E = P&L Deferred Tax Impact',
    });
    discSheet.getCell(`E${dtNet.number}`).value = curMovementCell(
        dtNet.number, repCum.netDeferredTax, repBeg?.netDeferredTax ?? 0, repCur.netDeferredTax
    );
    dtNet.font = { bold: true };

    const dtTempDiff = addDiscRow({
        item: 'Net Temporary Timing Difference (Closing Liab − Closing ROU)',
        cum: { formula: `C${bsLiabRow.number}-C${bsRouRow.number}`, result: repCum.totalTemporaryTimingDifference } as any,
        beg: hasBeg ? ({ formula: `D${bsLiabRow.number}-D${bsRouRow.number}`, result: repBeg!.totalTemporaryTimingDifference } as any) : 0,
        ref: 'Deductible / (Taxable) temporary difference (Ind AS 12)',
    });
    discSheet.getCell(`E${dtTempDiff.number}`).value = curMovementCell(
        dtTempDiff.number, repCum.totalTemporaryTimingDifference, repBeg?.totalTemporaryTimingDifference ?? 0, repCur.totalTemporaryTimingDifference
    );

    const mainDiscEndRow = discRowCursor - 1;

    // Format all numeric currency cells in main comparative table with exact 2-decimal accounting format
    for (let rr = 9; rr <= mainDiscEndRow; rr++) {
        if (nonCurrencyDiscRows.has(rr)) continue;
        ['C', 'D', 'E'].forEach(col => {
            const cell = discSheet.getCell(`${col}${rr}`);
            if (cell.value !== '' && cell.value != null) {
                cell.numFmt = DISC_NUM_FMT;
            }
        });
    }
    [rCheckRow, lCheckRow].forEach(chk => {
        for (let c = 2; c <= 6; c++) {
            chk.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
            chk.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
        }
    });
    applyTableBorders(discSheet, 4, mainDiscEndRow, 2, 6, [
        rCloseRow.number,
        lCloseRow.number,
        cfTotalRow.number,
        mTot.number,
        mPv.number,
        dtNet.number,
    ]);

    addDiscRow({});
    const discBreakdownJump = addDiscRow({ item: 'Open ROU Asset-Class & Lease-wise Breakdown Schedules →' });
    const discBkCell = discSheet.getCell(`B${discBreakdownJump.number}`);
    discBkCell.value = {
        formula: `HYPERLINK("#'Breakdown Schedules'!A1","Open ROU Asset-Class & Lease-wise Breakdown Schedules →")`,
        result: 'Open ROU Asset-Class & Lease-wise Breakdown Schedules →',
    } as any;
    discBkCell.font = { bold: true, color: { argb: 'FF4F46E5' }, underline: true };

    const discBackRow = addDiscRow({ item: 'Back to Lead Sheet' });
    const discBackCell = discSheet.getCell(`B${discBackRow.number}`);
    discBackCell.value = {
        formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
        result: 'Back to Lead Sheet',
    } as any;
    discBackCell.font = { color: { argb: 'FF2563EB' }, underline: true };

    // ---------- Sheet N+0.5: Breakdown Schedules (Asset-Class ROU Roll-Forward & Lease-wise Period Breakdown) ----------
    //   Dedicated clean 9-column sheet so 'Disclosures (Ind AS 116)' remains a crisp 5-column executive note!
    const bdSheet = workbook.addWorksheet('Breakdown Schedules', {
        properties: { tabColor: { argb: 'FF475569' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(bdSheet, `Statutory Breakdown Schedules — As of ${formatDdMmYyyy(reportingDateIso)}`);
    [3, 34, 16, 18, 20, 20, 20, 20, 20, 22].forEach((w, idx) => { bdSheet.getColumn(idx + 1).width = w; });

    let bdCursor = 4;
    const acTitleRow = bdSheet.getRow(bdCursor++);
    acTitleRow.getCell(2).value = 'A. ROU Asset Roll-Forward by Asset Class (Current Period — Ind AS 116.53 / Schedule III)';
    acTitleRow.getCell(2).font = { bold: true, size: 11, color: { argb: 'FF1E1B4B' } };
    const acHdrRowNum = bdCursor++;
    const acHeaders = ['Asset Class', 'Leases', 'Opening ROU', 'Additions', 'Modifications', 'Depreciation', 'Impairment', 'Derecognitions', 'Closing ROU'];
    acHeaders.forEach((h, idx) => { bdSheet.getRow(acHdrRowNum).getCell(idx + 2).value = h; });
    styleHeaderRow(bdSheet, acHdrRowNum, 2, 10, 'FF312E81');

    const acFirstDataRow = bdCursor;
    repCur.rouRollForwardByAssetClass.forEach(ac => {
        const r = bdSheet.getRow(bdCursor++);
        r.getCell(2).value = ac.assetClass;
        r.getCell(3).value = ac.leaseCount;
        r.getCell(4).value = ac.openingRou;
        r.getCell(5).value = ac.additions;
        r.getCell(6).value = ac.modifications;
        r.getCell(7).value = ac.depreciationForPeriod;
        r.getCell(8).value = ac.impairmentForPeriod;
        r.getCell(9).value = ac.derecognitions;
        r.getCell(10).value = {
            formula: `D${r.number}+E${r.number}+F${r.number}-G${r.number}-H${r.number}-I${r.number}`,
            result: ac.closingRou,
        } as any;
        for (let c = 4; c <= 10; c++) r.getCell(c).numFmt = DISC_NUM_FMT;
    });
    if (repCur.rouRollForwardByAssetClass.length > 0) {
        const acLastDataRow = bdCursor - 1;
        const acTotRow = bdSheet.getRow(bdCursor++);
        acTotRow.getCell(2).value = 'TOTAL ROU BY ASSET CLASS';
        acTotRow.getCell(3).value = { formula: `SUM(C${acFirstDataRow}:C${acLastDataRow})` } as any;
        ['D', 'E', 'F', 'G', 'H', 'I', 'J'].forEach((col, i) => {
            acTotRow.getCell(4 + i).value = { formula: `SUM(${col}${acFirstDataRow}:${col}${acLastDataRow})` } as any;
            acTotRow.getCell(4 + i).numFmt = DISC_NUM_FMT;
        });
        for (let c = 2; c <= 10; c++) {
            acTotRow.getCell(c).font = { bold: true };
            acTotRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
        }
        applyTableBorders(bdSheet, acHdrRowNum, acTotRow.number, 2, 10, [acTotRow.number]);
    }

    bdCursor++;
    const ldTitleRow = bdSheet.getRow(bdCursor++);
    ldTitleRow.getCell(2).value = 'B. Lease-wise Period Breakdown (Current Period)';
    ldTitleRow.getCell(2).font = { bold: true, size: 11, color: { argb: 'FF1E1B4B' } };
    const ldHdrRowNum = bdCursor++;
    const ldHeaders = ['Lease Title', 'Scope', 'Period', 'Closing Liability', 'Period Interest', 'Period Payment', 'Closing ROU', 'Period Depreciation', 'Status'];
    ldHeaders.forEach((h, idx) => { bdSheet.getRow(ldHdrRowNum).getCell(idx + 2).value = h; });
    styleHeaderRow(bdSheet, ldHdrRowNum, 2, 10, 'FF0F172A');

    const ldFirstDataRow = bdCursor;
    repSnap.leaseDetails.forEach(d => {
        const r = bdSheet.getRow(bdCursor++);
        const stLabel = d.isNotYetCommenced
            ? 'Not Commenced'
            : (d.isExempt
                ? `Exempt (${d.exemptionType === 'LOW_VALUE' ? 'Low-Value' : 'Short-Term'})`
                : (d.isExpired ? 'Expired / Terminated' : 'Active'));
        r.getCell(2).value = sanitizeExcelText(d.title);
        r.getCell(3).value = d.scope;
        r.getCell(4).value = d.reportingPeriod;
        r.getCell(5).value = d.closingLiability;
        r.getCell(6).value = d.interestForPeriod;
        r.getCell(7).value = d.paymentForPeriod;
        r.getCell(8).value = d.closingROU;
        r.getCell(9).value = d.depreciationForPeriod;
        r.getCell(10).value = stLabel;
        for (let c = 5; c <= 9; c++) r.getCell(c).numFmt = DISC_NUM_FMT;
    });
    if (repSnap.leaseDetails.length > 0) {
        const ldLastDataRow = bdCursor - 1;
        const ldTotRow = bdSheet.getRow(bdCursor++);
        ldTotRow.getCell(2).value = 'TOTAL PORTFOLIO';
        ldTotRow.getCell(3).value = `${repSnap.leaseDetails.length} Lease(s)`;
        ['E', 'F', 'G', 'H', 'I'].forEach((col, i) => {
            ldTotRow.getCell(5 + i).value = { formula: `SUM(${col}${ldFirstDataRow}:${col}${ldLastDataRow})` } as any;
            ldTotRow.getCell(5 + i).numFmt = DISC_NUM_FMT;
        });
        for (let c = 2; c <= 10; c++) {
            ldTotRow.getCell(c).font = { bold: true };
            ldTotRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
        }
        applyTableBorders(bdSheet, ldHdrRowNum, ldTotRow.number, 2, 10, [ldTotRow.number]);
    }
    bdCursor++;
    const bdBackCell = bdSheet.getCell(`B${bdCursor}`);
    bdBackCell.value = {
        formula: `HYPERLINK("#'Disclosures (Ind AS 116)'!A1","← Back to Disclosures (Ind AS 116)")`,
        result: '← Back to Disclosures (Ind AS 116)',
    } as any;
    bdBackCell.font = { color: { argb: 'FF2563EB' }, underline: true };

    // ---------- Sheet N+0.75: Ind AS 118 (IFRS 18) P&L Category Mapping & MPM EBITDA Bridge ----------
    const i118Sheet = workbook.addWorksheet('Ind AS 118 (IFRS 18)', {
        properties: { tabColor: { argb: 'FF0D9488' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(
        i118Sheet,
        `Ind AS 118 / IFRS 18 Lease Presentation & MPM EBITDA Bridge — As of ${formatDdMmYyyy(reportingDateIso)}`
    );
    [3, 46, 22, 22, 22, 42].forEach((w, idx) => { i118Sheet.getColumn(idx + 1).width = w; });

    const i118Hdr = i118Sheet.getRow(4);
    i118Hdr.getCell(2).value = 'Ind AS 118 / IFRS 18 Line Item';
    i118Hdr.getCell(3).value = 'Cumulative Amount (INR)';
    i118Hdr.getCell(4).value = 'Beginning Amount (INR)';
    i118Hdr.getCell(5).value = 'Current Period Amount (INR)';
    i118Hdr.getCell(6).value = 'Category / Statutory Reference';
    styleHeaderRow(i118Sheet, 4, 2, 6, 'FF0F766E');

    const i118Cum = repCum.indAs118Presentation!;
    const i118Beg = repBeg?.indAs118Presentation ?? null;
    const i118Cur = repCur.indAs118Presentation!;
    let i118R = 5;
    const addI118Section = (title: string, ref: string) => {
        const r = i118Sheet.getRow(i118R++);
        r.getCell(2).value = title;
        r.getCell(6).value = ref;
        for (let c = 2; c <= 6; c++) {
            r.getCell(c).font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FF134E4A' } };
            r.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFCCFBF1' } };
        }
        return r;
    };
    const addI118Row = (
        label: string,
        cumVal: any,
        begVal: any,
        curVal: any,
        note: string,
        optsRow?: { bold?: boolean; fill?: string; isPct?: boolean }
    ) => {
        const r = i118Sheet.getRow(i118R++);
        r.getCell(2).value = label;
        r.getCell(3).value = cumVal;
        r.getCell(4).value = begVal;
        r.getCell(5).value = curVal;
        r.getCell(6).value = note;
        for (let c = 3; c <= 5; c++) {
            r.getCell(c).numFmt = optsRow?.isPct ? '0.00%' : DISC_NUM_FMT;
        }
        if (optsRow?.bold || optsRow?.fill) {
            for (let c = 2; c <= 6; c++) {
                if (optsRow.bold) r.getCell(c).font = { name: FONT_NAME, size: 10, bold: true };
                if (optsRow.fill) r.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: optsRow.fill } };
            }
        }
        return r;
    };

    addI118Section('1. OPERATING CATEGORY — Lease Income & Expenses', 'Ind AS 118 / IFRS 18 Para 52 & 83');
    const opDepRow = addI118Row(
        'Less: Depreciation of Right-of-Use (ROU) Assets',
        -i118Cum.operatingCategory.rouDepreciationExpense,
        -(i118Beg?.operatingCategory.rouDepreciationExpense ?? 0),
        -i118Cur.operatingCategory.rouDepreciationExpense,
        'Operating expense (disaggregated by nature per Para 83)'
    );
    const opStRow = addI118Row(
        'Less: Short-Term Lease Expense (Ind AS 116.5)',
        -i118Cum.operatingCategory.shortTermLeaseExpense,
        -(i118Beg?.operatingCategory.shortTermLeaseExpense ?? 0),
        -i118Cur.operatingCategory.shortTermLeaseExpense,
        'Operating expense (off-balance-sheet straight-line)'
    );
    const opLvRow = addI118Row(
        'Less: Low-Value Asset Lease Expense (Ind AS 116.5)',
        -i118Cum.operatingCategory.lowValueLeaseExpense,
        -(i118Beg?.operatingCategory.lowValueLeaseExpense ?? 0),
        -i118Cur.operatingCategory.lowValueLeaseExpense,
        'Operating expense (off-balance-sheet straight-line)'
    );
    const opVarRow = addI118Row(
        'Less: Variable Lease Payments Expense',
        -i118Cum.operatingCategory.variableLeaseExpense,
        -(i118Beg?.operatingCategory.variableLeaseExpense ?? 0),
        -i118Cur.operatingCategory.variableLeaseExpense,
        'Operating expense (Ind AS 116.53(e))'
    );
    const opModRow = addI118Row(
        'Add / (Less): Gain / (Loss) on Lease Modifications',
        i118Cum.operatingCategory.modificationGainLoss,
        i118Beg?.operatingCategory.modificationGainLoss ?? 0,
        i118Cur.operatingCategory.modificationGainLoss,
        'Operating — operational contract derecognition'
    );
    const opTermRow = addI118Row(
        'Add / (Less): Gain / (Loss) on Early Lease Terminations',
        i118Cum.operatingCategory.terminationGainLoss,
        i118Beg?.operatingCategory.terminationGainLoss ?? 0,
        i118Cur.operatingCategory.terminationGainLoss,
        'Operating — operational ROU/Liability exit'
    );
    const opSubRow = addI118Row(
        'Add: Sublease Income (Operating & Finance Subleases)',
        i118Cum.operatingCategory.subleaseIncome,
        i118Beg?.operatingCategory.subleaseIncome ?? 0,
        i118Cur.operatingCategory.subleaseIncome,
        'Operating (note: head-lease interest stays in Financing)'
    );
    const opTotRow = addI118Row(
        'Net Lease Impact in OPERATING PROFIT',
        { formula: `SUM(C${opDepRow.number}:C${opSubRow.number})`, result: i118Cum.operatingCategory.netOperatingImpact },
        { formula: `SUM(D${opDepRow.number}:D${opSubRow.number})`, result: i118Beg?.operatingCategory.netOperatingImpact ?? 0 },
        { formula: `SUM(E${opDepRow.number}:E${opSubRow.number})`, result: i118Cur.operatingCategory.netOperatingImpact },
        'Flows directly into mandatory Operating Profit subtotal',
        { bold: true, fill: 'FFF1F5F9' }
    );
    i118R++;

    addI118Section('2. FINANCING CATEGORY — Mandatory Type-2 Liability Interest & FX', 'Ind AS 118 / IFRS 18 Para 60–61 & B65');
    const finIntRow = addI118Row(
        'Less: Interest Expense on Lease Liabilities',
        -i118Cum.financingCategory.leaseLiabilityInterestExpense,
        -(i118Beg?.financingCategory.leaseLiabilityInterestExpense ?? 0),
        -i118Cur.financingCategory.leaseLiabilityInterestExpense,
        'Mandatory Financing (no offset vs sublease income)'
    );
    const finFxRow = addI118Row(
        'Add / (Less): FX Gain / (Loss) on Lease Liabilities',
        i118Cum.financingCategory.fxDifferencesOnLeaseLiability,
        i118Beg?.financingCategory.fxDifferencesOnLeaseLiability ?? 0,
        i118Cur.financingCategory.fxDifferencesOnLeaseLiability,
        'Follows underlying Lease Liability category (Para B65)'
    );
    const finTotRow = addI118Row(
        'Net Lease Impact in FINANCING CATEGORY',
        { formula: `SUM(C${finIntRow.number}:C${finFxRow.number})`, result: i118Cum.financingCategory.netFinancingImpact },
        { formula: `SUM(D${finIntRow.number}:D${finFxRow.number})`, result: i118Beg?.financingCategory.netFinancingImpact ?? 0 },
        { formula: `SUM(E${finIntRow.number}:E${finFxRow.number})`, result: i118Cur.financingCategory.netFinancingImpact },
        'Presented below Operating Profit & Profit Before Financing',
        { bold: true, fill: 'FFFEF3C7' }
    );
    const pbtTotRow = addI118Row(
        'TOTAL LEASE IMPACT ON PROFIT BEFORE TAX (Operating + Financing)',
        { formula: `C${opTotRow.number}+C${finTotRow.number}`, result: Number((i118Cum.operatingCategory.netOperatingImpact + i118Cum.financingCategory.netFinancingImpact).toFixed(2)) },
        { formula: `D${opTotRow.number}+D${finTotRow.number}`, result: Number(((i118Beg?.operatingCategory.netOperatingImpact ?? 0) + (i118Beg?.financingCategory.netFinancingImpact ?? 0)).toFixed(2)) },
        { formula: `E${opTotRow.number}+E${finTotRow.number}`, result: Number((i118Cur.operatingCategory.netOperatingImpact + i118Cur.financingCategory.netFinancingImpact).toFixed(2)) },
        'Reconciles 100% to Total Lease P&L in Disclosures (Ind AS 116)',
        { bold: true, fill: 'FFEEF2FF' }
    );
    i118R++;

    addI118Section('3. AUDITED MPM RECONCILIATION — Operating Profit to Pre-Ind AS 116 EBITDA', 'Ind AS 118 / IFRS 18 Para 121–125');
    const mpmDepRow = addI118Row(
        'Add Back: ROU Asset Depreciation (Non-Cash)',
        { formula: `-C${opDepRow.number}`, result: i118Cum.mpmLeaseEbitdaBridge.rouDepreciationAddedBack },
        { formula: `-D${opDepRow.number}`, result: i118Beg?.mpmLeaseEbitdaBridge.rouDepreciationAddedBack ?? 0 },
        { formula: `-E${opDepRow.number}`, result: i118Cur.mpmLeaseEbitdaBridge.rouDepreciationAddedBack },
        'Reverses Ind AS 116 ROU depreciation in Operating Profit'
    );
    const mpmMtRow = addI118Row(
        'Less / (Add): Non-Cash Mod & Termination (Gain) / Loss',
        { formula: `-(C${opModRow.number}+C${opTermRow.number})`, result: -i118Cum.mpmLeaseEbitdaBridge.nonCashModTermGainLossAdjusted },
        { formula: `-(D${opModRow.number}+D${opTermRow.number})`, result: -(i118Beg?.mpmLeaseEbitdaBridge.nonCashModTermGainLossAdjusted ?? 0) },
        { formula: `-(E${opModRow.number}+E${opTermRow.number})`, result: -i118Cur.mpmLeaseEbitdaBridge.nonCashModTermGainLossAdjusted },
        'Removes non-cash derecognition / remeasurement P&L'
    );
    const mpmRentRow = addI118Row(
        'Less: Cash Lease Payments on Capitalised Leases',
        -i118Cum.mpmLeaseEbitdaBridge.leaseCashRentPaid,
        -(i118Beg?.mpmLeaseEbitdaBridge.leaseCashRentPaid ?? 0),
        -i118Cur.mpmLeaseEbitdaBridge.leaseCashRentPaid,
        'Deducts actual contractual cash rent (Principal + Interest)'
    );
    const mpmNetRow = addI118Row(
        'Net Lease Bridge (Operating Profit → Pre-Ind AS 116 EBITDA)',
        { formula: `SUM(C${mpmDepRow.number}:C${mpmRentRow.number})`, result: i118Cum.mpmLeaseEbitdaBridge.netOperatingProfitToPreIndAs116EbitdaAdjust },
        { formula: `SUM(D${mpmDepRow.number}:D${mpmRentRow.number})`, result: i118Beg?.mpmLeaseEbitdaBridge.netOperatingProfitToPreIndAs116EbitdaAdjust ?? 0 },
        { formula: `SUM(E${mpmDepRow.number}:E${mpmRentRow.number})`, result: i118Cur.mpmLeaseEbitdaBridge.netOperatingProfitToPreIndAs116EbitdaAdjust },
        'Single audited MPM footnote reconciliation (Para 123)',
        { bold: true, fill: 'FFFEF3C7' }
    );
    const mpmTaxRateDec = i118Cur.mpmLeaseEbitdaBridge.applicableTaxRatePct / 100;
    const mpmTaxRow = addI118Row(
        `Income Tax Effect on MPM Lease Bridge (${i118Cur.mpmLeaseEbitdaBridge.applicableTaxRatePct.toFixed(1)}%)`,
        { formula: `ROUND(C${mpmNetRow.number}*${mpmTaxRateDec},2)`, result: i118Cum.mpmLeaseEbitdaBridge.estimatedTaxEffectOnBridge },
        { formula: `ROUND(D${mpmNetRow.number}*${mpmTaxRateDec},2)`, result: i118Beg?.mpmLeaseEbitdaBridge.estimatedTaxEffectOnBridge ?? 0 },
        { formula: `ROUND(E${mpmNetRow.number}*${mpmTaxRateDec},2)`, result: i118Cur.mpmLeaseEbitdaBridge.estimatedTaxEffectOnBridge },
        'Mandatory income tax effect disclosure per Para 123(c)'
    );
    i118R++;

    addI118Section('4. AMENDED IND AS 7 / IAS 7 CASH FLOW STATEMENT MAPPING (CURRENT PERIOD)', 'Indirect Cash Flows start from Operating Profit');
    const cfAmtRows: Array<[string, number, string]> = [
        ['Lease Principal Repaid', repCur.cashFlowDisclosure.principalPaidFinancing, 'Financing Cash Outflow'],
        ['Lease Interest Paid', repCur.cashFlowDisclosure.interestPaidFinancing, 'Financing Cash Outflow (Mandatory for General Corporates)'],
        ['Short-Term, Low-Value & Variable Lease Payments', Number((repCur.cashFlowDisclosure.shortTermAndLowValueOperating + repCur.cashFlowDisclosure.variableLeasePaymentsOperating).toFixed(2)), 'Operating Cash Outflow'],
        ['Total Cash Outflow for Leases (Ind AS 116.53(g))', repCur.cashFlowDisclosure.totalCashOutflowForLeases, 'Reconciles 100% to Cash Flow Disclosure'],
    ];
    cfAmtRows.forEach(([k, amt, cat], idx) => {
        const isTot = idx === cfAmtRows.length - 1;
        addI118Row(k, '', '', amt, cat, isTot ? { bold: true, fill: 'FFF1F5F9' } : undefined);
    });
    applyTableBorders(i118Sheet, 4, i118R - 1, 2, 6, [opTotRow.number, finTotRow.number, pbtTotRow.number, mpmNetRow.number, mpmTaxRow.number, i118R - 1]);
    i118R++;
    const i118Back = i118Sheet.getCell(`B${i118R}`);
    i118Back.value = {
        formula: `HYPERLINK("#'Disclosures (Ind AS 116)'!A1","← Back to Disclosures (Ind AS 116)")`,
        result: '← Back to Disclosures (Ind AS 116)',
    } as any;
    i118Back.font = { color: { argb: 'FF2563EB' }, underline: true };

    // ---------- Sheet N+1: FY-by-FY Disclosures (Year wise Summary — Col B..J, Row 4 Header) ----------
    const fyBuckets = new Map<string, {
        intRefs: string[];
        depRefs: string[];
        payRefs: string[];
        termLiabRefs: string[];
        termRouRefs: string[];
        termPenVal: number;
        intVal: number;
        depVal: number;
        payVal: number;
        termLiabVal: number;
        termRouVal: number;
        fyEndDate: Date;
    }>();

    const getFyLabel = (d: Date): { label: string; fyEnd: Date } => {
        const y = d.getUTCMonth() + 1 >= 4 ? d.getUTCFullYear() : d.getUTCFullYear() - 1;
        const endShort = String((y + 1) % 100).padStart(2, '0');
        return { label: `FY ${y}-${endShort}`, fyEnd: new Date(Date.UTC(y + 1, 2, 31)) };
    };

    opts.leases.forEach((lease, lIndex) => {
        const tabName = workbook.worksheets[2 + lIndex]?.name || `Lease ${lIndex + 1}`;
        const esc = tabName.replace(/'/g, "''");
        const sched = Array.isArray(lease.schedule) ? lease.schedule : [];
        const isEx = Boolean(lease.isExempt) || (sched.length > 0 && Boolean(sched[0].isExemptExpense));
        if (isEx) return; // Exempt leases are off-BS operating expenses, not Liability/ROU amortisation
        const rowsByFy = new Map<string, {
            intRows: number[];
            depRows: number[];
            payRows: number[];
            termLiabRefs: string[];
            termRouRefs: string[];
            termPenVal: number;
            intVal: number;
            depVal: number;
            payVal: number;
            termLiabVal: number;
            termRouVal: number;
            fyEnd: Date;
        }>();

        sched.forEach((r, idx) => {
            if (!r.date) return;
            const rd = parseIsoDateUTC(r.date);
            const { label, fyEnd } = getFyLabel(rd);
            if (!rowsByFy.has(label)) {
                rowsByFy.set(label, {
                    intRows: [], depRows: [], payRows: [],
                    termLiabRefs: [], termRouRefs: [], termPenVal: 0,
                    intVal: 0, depVal: 0, payVal: 0, termLiabVal: 0, termRouVal: 0,
                    fyEnd,
                });
            }
            const b = rowsByFy.get(label)!;
            const xlRow = idx + SCHED_START_ROW;
            if (r.isTerminationRow) {
                b.termLiabRefs.push(`'${esc}'!D${xlRow}`);
                b.termRouRefs.push(`'${esc}'!I${xlRow}`);
                b.termLiabVal += safeNum(r.openingBalance);
                b.termRouVal += safeNum(r.openingRou);
                b.termPenVal += safeNum(r.payment);
            } else {
                b.intRows.push(xlRow);
                b.depRows.push(xlRow);
                b.payRows.push(xlRow);
                b.intVal += safeNum(r.interest);
                b.depVal += safeNum(r.depreciation);
                b.payVal += safeNum(r.payment);
            }
        });

        for (const [fy, b] of rowsByFy.entries()) {
            if (!fyBuckets.has(fy)) {
                fyBuckets.set(fy, {
                    intRefs: [], depRefs: [], payRefs: [],
                    termLiabRefs: [], termRouRefs: [], termPenVal: 0,
                    intVal: 0, depVal: 0, payVal: 0, termLiabVal: 0, termRouVal: 0,
                    fyEndDate: b.fyEnd,
                });
            }
            const target = fyBuckets.get(fy)!;
            target.intRefs.push(...compressRowsToSumRefs(esc, 'F', b.intRows));
            target.depRefs.push(...compressRowsToSumRefs(esc, 'J', b.depRows));
            target.payRefs.push(...compressRowsToSumRefs(esc, 'E', b.payRows));
            target.termLiabRefs.push(...b.termLiabRefs);
            target.termRouRefs.push(...b.termRouRefs);
            target.termPenVal += b.termPenVal;
            target.intVal += b.intVal;
            target.depVal += b.depVal;
            target.payVal += b.payVal;
            target.termLiabVal += b.termLiabVal;
            target.termRouVal += b.termRouVal;
        }
    });

    const sortedFys = Array.from(fyBuckets.keys()).sort();
    const fySheet = workbook.addWorksheet('FY-by-FY Disclosures', {
        properties: { tabColor: { argb: 'FF0284C7' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    writeSheetBanner(fySheet, 'Year wise Summary');
    [3, 16, 22, 22, 22, 24, 24, 26, 24, 24].forEach((w, idx) => { fySheet.getColumn(idx + 1).width = w; });

    const fyHeaders = [
        'Financial Year', 'Interest Expense (P&L)', 'ROU Depreciation (P&L)',
        'Scheduled Cash Payments', 'Liab Derecognised (Term.)', 'ROU Derecognised (Term.)',
        'Gain / (Loss) on Termination', 'Closing Liability (FY End)', 'Closing ROU Asset (FY End)',
    ];
    fyHeaders.forEach((h, idx) => {
        fySheet.getRow(4).getCell(idx + 2).value = h;
    });
    styleHeaderRow(fySheet, 4, 2, 10, 'FF0369A1');

    const FY_START_ROW = 5;
    sortedFys.forEach((fy, idx) => {
        const b = fyBuckets.get(fy)!;
        const rn = FY_START_ROW + idx;
        const closeLiabRefs: string[] = [];
        const closeRouRefs: string[] = [];
        let closeLiabVal = 0;
        let closeRouVal = 0;

        opts.leases.forEach((lease, lIndex) => {
            const tabName = workbook.worksheets[2 + lIndex]?.name || `Lease ${lIndex + 1}`;
            const esc = tabName.replace(/'/g, "''");
            const sched = Array.isArray(lease.schedule) ? lease.schedule : [];
            const isEx = Boolean(lease.isExempt) || (sched.length > 0 && Boolean(sched[0].isExemptExpense));
            if (isEx) return;
            const commD = lease.commencementDate ? parseIsoDateUTC(lease.commencementDate) : null;
            if (commD && b.fyEndDate < commD) return;
            let lastIdx = -1;
            for (let i = 0; i < sched.length; i++) {
                if (sched[i].date && parseIsoDateUTC(sched[i].date!) <= b.fyEndDate) {
                    lastIdx = i;
                }
            }
            if (lastIdx >= 0) {
                closeLiabRefs.push(`'${esc}'!H${lastIdx + SCHED_START_ROW}`);
                closeRouRefs.push(`'${esc}'!K${lastIdx + SCHED_START_ROW}`);
                closeLiabVal += safeNum(sched[lastIdx].closingBalance);
                closeRouVal += safeNum(sched[lastIdx].closingRou);
            }
        });

        const rObj = fySheet.getRow(rn);
        rObj.getCell(2).value = fy; // B
        rObj.getCell(3).value = sumFormula(b.intRefs, b.intVal); // C
        rObj.getCell(4).value = sumFormula(b.depRefs, b.depVal); // D
        rObj.getCell(5).value = sumFormula(b.payRefs, b.payVal); // E
        rObj.getCell(6).value = sumFormula(b.termLiabRefs, b.termLiabVal); // F
        rObj.getCell(7).value = sumFormula(b.termRouRefs, b.termRouVal); // G
        const glVal = b.termLiabVal - b.termRouVal - b.termPenVal;
        rObj.getCell(8).value = b.termPenVal > 0
            ? ({ formula: `F${rn}-G${rn}-${Number(b.termPenVal.toFixed(4))}`, result: Number(glVal.toFixed(2)) } as any)
            : ({ formula: `F${rn}-G${rn}`, result: Number(glVal.toFixed(2)) } as any); // H
        rObj.getCell(9).value = sumFormula(closeLiabRefs, closeLiabVal); // I
        rObj.getCell(10).value = sumFormula(closeRouRefs, closeRouVal); // J
        for (let c = 3; c <= 10; c++) rObj.getCell(c).numFmt = ACCT_NUM_FMT;
    });
    let fyTotalRowNum: number | null = null;
    let fyCheckRowNum: number | null = null;
    if (sortedFys.length > 0) {
        const lastFyRow = FY_START_ROW + sortedFys.length - 1;
        fyTotalRowNum = lastFyRow + 1;
        const fyTot = fySheet.getRow(fyTotalRowNum);
        fyTot.getCell(2).value = 'Total';
        fyTot.getCell(3).value = { formula: `SUM(C${FY_START_ROW}:C${lastFyRow})` } as any;
        fyTot.getCell(4).value = { formula: `SUM(D${FY_START_ROW}:D${lastFyRow})` } as any;
        fyTot.getCell(5).value = { formula: `SUM(E${FY_START_ROW}:E${lastFyRow})` } as any;
        fyTot.getCell(6).value = { formula: `SUM(F${FY_START_ROW}:F${lastFyRow})` } as any;
        fyTot.getCell(7).value = { formula: `SUM(G${FY_START_ROW}:G${lastFyRow})` } as any;
        fyTot.getCell(8).value = { formula: `SUM(H${FY_START_ROW}:H${lastFyRow})` } as any;
        for (let c = 2; c <= 10; c++) {
            const cell = fyTot.getCell(c);
            cell.font = { name: FONT_NAME, size: 10, bold: true };
            cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
            if (c >= 3 && c <= 8) cell.numFmt = ACCT_NUM_FMT;
        }
        fyCheckRowNum = fyTotalRowNum + 1;
        const fyChk = fySheet.getRow(fyCheckRowNum);
        fyChk.getCell(2).value = 'Check vs. Lead Sheet';
        fyChk.getCell(3).value = { formula: `ROUND(C${fyTotalRowNum}-'Lead Sheet'!L${leadTotalRowNum},2)`, result: 0 } as any;
        fyChk.getCell(4).value = { formula: `ROUND(D${fyTotalRowNum}-'Lead Sheet'!M${leadTotalRowNum},2)`, result: 0 } as any;
        for (let c = 2; c <= 10; c++) {
            fyChk.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
            fyChk.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
        }
        fyChk.getCell(3).numFmt = ACCT_NUM_FMT;
        fyChk.getCell(4).numFmt = ACCT_NUM_FMT;
        applyTableBorders(fySheet, 4, fyCheckRowNum, 2, 10, [fyTotalRowNum]);

        const fyBackCell = fySheet.getCell(`B${fyCheckRowNum + 2}`);
        fyBackCell.value = {
            formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
            result: 'Back to Lead Sheet',
        } as any;
        fyBackCell.font = { name: FONT_NAME, size: 10, color: { argb: 'FF2563EB' }, underline: true };
    }

    // ---------- Sheet N+2: Terminations & Amendments Register (Col B..I, Row 5 Header) ----------
    interface TermEventRow {
        id: string;
        title: string;
        date: string;
        reason: string;
        esc: string;
        excelRow: number;
        liab: number;
        rou: number;
        penalty: number;
        gainLoss: number;
    }
    interface ModEventRow {
        id: string;
        title: string;
        date: string;
        period: number;
        reason: string;
        prevLiab: number;
        newLiab: number;
        rouAdj: number;
        prevIbr: number;
        newIbr: number;
        gainLoss: number;
    }

    const portfolioTerms: TermEventRow[] = [];
    const portfolioMods: ModEventRow[] = [];

    opts.leases.forEach((lease, lIndex) => {
        const tabName = workbook.worksheets[2 + lIndex]?.name || `Lease ${lIndex + 1}`;
        const esc = tabName.replace(/'/g, "''");
        const sched = Array.isArray(lease.schedule) ? lease.schedule : [];
        const isEx = Boolean(lease.isExempt) || (sched.length > 0 && Boolean(sched[0].isExemptExpense));
        if (isEx) return; // Exempt leases are off-BS operating expenses, not Liability/ROU amortisation
        const leaseId = sanitizeExcelText(lease.id || `LSE-${String(lIndex + 1).padStart(3, '0')}`);
        const leaseTitle = sanitizeExcelText(lease.title || `Lease ${lIndex + 1}`);

        sched.forEach((r, idx) => {
            if (r.isTerminationRow) {
                const liab = safeNum(r.openingBalance);
                const rou = safeNum(r.openingRou);
                const penalty = safeNum(r.payment);
                const gl = lease.terminationGainLoss != null ? safeNum(lease.terminationGainLoss) : (liab - rou - penalty);
                portfolioTerms.push({
                    id: leaseId,
                    title: leaseTitle,
                    date: r.date ? formatDdMmYyyy(r.date) : (lease.terminationDate ? formatDdMmYyyy(lease.terminationDate) : ''),
                    reason: sanitizeExcelText(lease.terminationReason || 'Early Exit / Termination'),
                    esc,
                    excelRow: idx + SCHED_START_ROW,
                    liab,
                    rou,
                    penalty,
                    gainLoss: gl,
                });
            }
        });

        const modsList = Array.isArray(lease.modificationHistory) ? lease.modificationHistory : [];
        if (modsList.length > 0) {
            modsList.forEach(m => {
                portfolioMods.push({
                    id: leaseId,
                    title: leaseTitle,
                    date: m.effectiveDate ? formatDdMmYyyy(m.effectiveDate) : '',
                    period: safeNum(m.effectivePeriod),
                    reason: sanitizeExcelText(m.reason || 'Lease Modification / Remeasurement'),
                    prevLiab: safeNum(m.previousLiability),
                    newLiab: safeNum(m.newLiability),
                    rouAdj: safeNum(m.rouAdjustment),
                    prevIbr: safeNum(m.previousIBR),
                    newIbr: safeNum(m.newIBR),
                    gainLoss: safeNum(m.gainLoss),
                });
            });
        } else {
            for (let idx = 1; idx < sched.length; idx++) {
                const prev = sched[idx - 1];
                const cur = sched[idx];
                if (cur.isTerminationRow) continue;
                const lJump = safeNum(cur.openingBalance) - safeNum(prev.closingBalance);
                const rJump = safeNum(cur.openingRou) - safeNum(prev.closingRou);
                if (cur.isModificationPoint || Math.abs(lJump) > 0.5 || Math.abs(rJump) > 0.5) {
                    portfolioMods.push({
                        id: leaseId,
                        title: leaseTitle,
                        date: cur.date ? formatDdMmYyyy(cur.date) : '',
                        period: safeNum(cur.period),
                        reason: 'Lease Remeasurement / Amendment',
                        prevLiab: safeNum(prev.closingBalance),
                        newLiab: safeNum(cur.openingBalance),
                        rouAdj: rJump,
                        prevIbr: safeNum(lease.discountRate),
                        newIbr: safeNum(lease.discountRate),
                        gainLoss: 0,
                    });
                }
            }
        }
    });

    let hasEventsSheet = false;
    let termJeCheckRowNum: number | null = null;
    if (portfolioTerms.length > 0 || portfolioMods.length > 0) {
        hasEventsSheet = true;
        const eventsSheet = workbook.addWorksheet('Terminations & Amendments', {
            properties: { tabColor: { argb: 'FF991B1B' } },
            pageSetup: CLEAN_PAGE_SETUP,
        });
        writeSheetBanner(eventsSheet, 'Terminations & Amendments');
        [3, 18, 30, 16, 36, 22, 22, 22, 22].forEach((w, idx) => { eventsSheet.getColumn(idx + 1).width = w; });

        const evHeaders = [
            'Lease ID', 'Contract Title', 'Effective Date', 'Event / Reason',
            'Liability Derec. / Before', 'ROU Derec. / Liab After', 'Penalty / Liab Change', 'Gain/(Loss) / ROU Adj',
        ];
        evHeaders.forEach((h, idx) => { eventsSheet.getRow(5).getCell(idx + 2).value = h; });
        styleHeaderRow(eventsSheet, 5, 2, 9, 'FF7F1D1D');

        let evCursor = 6;
        const addEvRow = (cols: any[]) => {
            const r = eventsSheet.getRow(evCursor++);
            cols.forEach((v, idx) => { if (v !== undefined) r.getCell(idx + 2).value = v; });
            return r;
        };

        if (portfolioTerms.length > 0) {
            const tSec = addEvRow(['A. EARLY LEASE TERMINATIONS (Ind AS 116.46(a))']);
            tSec.getCell(2).font = { bold: true, color: { argb: 'FF991B1B' } };
            const tHdr = addEvRow([
                'Lease ID', 'Contract Title', 'Termination Date', 'Reason',
                'Liability Derecognised', 'ROU Derecognised', 'Penalty Paid', 'Gain / (Loss) in P&L',
            ]);
            styleHeaderRow(eventsSheet, tHdr.number, 2, 9, 'FF991B1B');

            const firstTRow = tHdr.number + 1;
            portfolioTerms.forEach(t => {
                const row = addEvRow([
                    t.id, t.title, t.date, t.reason,
                    { formula: `'${t.esc}'!D${t.excelRow}`, result: t.liab } as any,
                    { formula: `'${t.esc}'!I${t.excelRow}`, result: t.rou } as any,
                    { formula: `'${t.esc}'!E${t.excelRow}`, result: t.penalty } as any,
                    null,
                ]);
                const rn = row.number;
                eventsSheet.getCell(`I${rn}`).value = {
                    formula: `F${rn}-G${rn}-H${rn}`,
                    result: Number(t.gainLoss.toFixed(2)),
                } as any;
                for (let c = 2; c <= 9; c++) {
                    row.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFEF2F2' } };
                    if (c >= 6) row.getCell(c).numFmt = ACCT_NUM_FMT;
                }
            });
            const lastTRow = firstTRow + portfolioTerms.length - 1;
            const tTot = addEvRow([
                'TOTAL TERMINATIONS',
                `${portfolioTerms.length} lease(s)`,
                '', '',
                { formula: firstTRow === lastTRow ? `SUM(F${firstTRow})` : `SUM(F${firstTRow}:F${lastTRow})` } as any,
                { formula: firstTRow === lastTRow ? `SUM(G${firstTRow})` : `SUM(G${firstTRow}:G${lastTRow})` } as any,
                { formula: firstTRow === lastTRow ? `SUM(H${firstTRow})` : `SUM(H${firstTRow}:H${lastTRow})` } as any,
                { formula: firstTRow === lastTRow ? `SUM(I${firstTRow})` : `SUM(I${firstTRow}:I${lastTRow})` } as any,
            ]);
            tTot.font = { bold: true };
            for (let c = 6; c <= 9; c++) tTot.getCell(c).numFmt = ACCT_NUM_FMT;
            addEvRow([]);

            // Balanced Termination Journal Entries
            const tJeHdr = addEvRow(['JE Ref', 'Lease / Account', 'Date', 'Narration', 'Debit (INR)', 'Credit (INR)']);
            styleHeaderRow(eventsSheet, tJeHdr.number, 2, 7, 'FF0F172A');
            const firstJeRow = tJeHdr.number + 1;
            portfolioTerms.forEach((t, idx) => {
                const srcRow = firstTRow + idx;
                const j1 = addEvRow([`TERM-${idx + 1}`, `${t.title} — Lease Liability`, t.date, 'Derecognize remaining lease liability', { formula: `F${srcRow}`, result: t.liab } as any, 0]);
                const j2 = addEvRow([`TERM-${idx + 1}`, `${t.title} — Right-of-Use Asset`, t.date, 'Derecognize remaining ROU asset', 0, { formula: `G${srcRow}`, result: t.rou } as any]);
                j1.getCell(6).numFmt = ACCT_NUM_FMT; j1.getCell(7).numFmt = ACCT_NUM_FMT;
                j2.getCell(6).numFmt = ACCT_NUM_FMT; j2.getCell(7).numFmt = ACCT_NUM_FMT;
                if (t.penalty > 0) {
                    const jp = addEvRow([`TERM-${idx + 1}`, `${t.title} — Cash / Bank`, t.date, 'Early termination penalty paid', 0, { formula: `H${srcRow}`, result: t.penalty } as any]);
                    jp.getCell(6).numFmt = ACCT_NUM_FMT; jp.getCell(7).numFmt = ACCT_NUM_FMT;
                }
                const jgl = addEvRow([
                    `TERM-${idx + 1}`,
                    t.gainLoss >= 0 ? `${t.title} — Gain on Termination (P&L)` : `${t.title} — Loss on Termination (P&L)`,
                    t.date,
                    'Ind AS 116.46(a) net termination impact',
                    t.gainLoss < 0 ? ({ formula: `ABS(I${srcRow})`, result: Number(Math.abs(t.gainLoss).toFixed(2)) } as any) : 0,
                    t.gainLoss >= 0 ? ({ formula: `I${srcRow}`, result: Number(t.gainLoss.toFixed(2)) } as any) : 0,
                ]);
                jgl.getCell(6).numFmt = ACCT_NUM_FMT; jgl.getCell(7).numFmt = ACCT_NUM_FMT;
            });
            const lastJeRow = evCursor - 1;
            const jeTotRow = addEvRow([
                'TOTAL JE',
                'Balanced Debits & Credits',
                '', '',
                { formula: `SUM(F${firstJeRow}:F${lastJeRow})` } as any,
                { formula: `SUM(G${firstJeRow}:G${lastJeRow})` } as any,
            ]);
            for (let c = 2; c <= 7; c++) {
                jeTotRow.getCell(c).font = { name: FONT_NAME, size: 10, bold: true };
                jeTotRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
            }
            jeTotRow.getCell(6).numFmt = ACCT_NUM_FMT;
            jeTotRow.getCell(7).numFmt = ACCT_NUM_FMT;
            const jeChkRow = addEvRow([
                'JE Check',
                'Debit − Credit Difference (must be 0)',
                '', '',
                { formula: `ROUND(F${jeTotRow.number}-G${jeTotRow.number},2)`, result: 0 } as any,
                { formula: `IF(ABS(F${jeTotRow.number}-G${jeTotRow.number})<=0.01,"PASS","CHECK")`, result: 'PASS' } as any,
            ]);
            termJeCheckRowNum = jeChkRow.number;
            for (let c = 2; c <= 7; c++) {
                jeChkRow.getCell(c).font = { name: FONT_NAME, size: 9.5, italic: true, color: { argb: 'FF047857' } };
                jeChkRow.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
            }
            jeChkRow.getCell(6).numFmt = ACCT_NUM_FMT;
            applyTableBorders(eventsSheet, tHdr.number, tTot.number, 2, 9, [tTot.number]);
            applyTableBorders(eventsSheet, tJeHdr.number, jeChkRow.number, 2, 7, [jeTotRow.number]);
            addEvRow([]);
        }

        if (portfolioMods.length > 0) {
            const mSec = addEvRow(['B. LEASE MODIFICATIONS & AMENDMENTS (Ind AS 116.39–46)']);
            mSec.getCell(2).font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FF92400E' } };
            const mHdr = addEvRow([
                'Lease ID', 'Contract Title', 'Effective Date', 'Change Summary',
                'Liability Before', 'Liability After', 'Liability Change', 'ROU Adjustment',
            ]);
            styleHeaderRow(eventsSheet, mHdr.number, 2, 9, 'FF92400E');

            portfolioMods.forEach(m => {
                const row = addEvRow([
                    m.id, m.title, m.date,
                    `P${m.period}: ${m.reason} (IBR ${m.prevIbr}% → ${m.newIbr}%)`,
                    m.prevLiab, m.newLiab, null, m.rouAdj,
                ]);
                const rn = row.number;
                eventsSheet.getCell(`H${rn}`).value = {
                    formula: `G${rn}-F${rn}`,
                    result: Number((m.newLiab - m.prevLiab).toFixed(2)),
                } as any;
                for (let c = 2; c <= 9; c++) {
                    row.getCell(c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFFFBEB' } };
                    if (c >= 6) row.getCell(c).numFmt = ACCT_NUM_FMT;
                }
            });
            applyTableBorders(eventsSheet, mHdr.number, evCursor - 1, 2, 9);
            addEvRow([]);
        }
        const evBack = addEvRow(['Back to Lead Sheet']);
        evBack.getCell(2).value = {
            formula: `HYPERLINK("#'Lead Sheet'!A1","Back to Lead Sheet")`,
            result: 'Back to Lead Sheet',
        } as any;
        evBack.getCell(2).font = { name: FONT_NAME, size: 10, color: { argb: 'FF2563EB' }, underline: true };
    }

    // Apply borders to Lead Sheet main table
    if (opts.leases.length > 0) {
        applyTableBorders(leadSheet, 4, leadTotalRowNum, 2, 14, [leadTotalRowNum]);
    }

    // Quick jump links on Lead Sheet (Col B, 2 rows below PORTFOLIO TOTAL)
    let leadJumpRow = leadTotalRowNum + 2;
    const addLeadJump = (targetSheet: string, label: string, colorArgb: string) => {
        const cell = leadSheet.getCell(`B${leadJumpRow++}`);
        cell.value = {
            formula: `HYPERLINK("#'${targetSheet}'!A1","${label}")`,
            result: label,
        } as any;
        cell.font = { name: FONT_NAME, size: 10, bold: true, color: { argb: colorArgb }, underline: true };
    };
    addLeadJump('Disclosures (Ind AS 116)', 'Open Ind AS 116 Disclosures Pack →', 'FF4F46E5');
    addLeadJump('Breakdown Schedules', 'Open Asset-Class & Lease-wise Breakdowns →', 'FF475569');
    addLeadJump('FY-by-FY Disclosures', 'Open FY-by-FY Disclosures Summary →', 'FF0284C7');
    if (hasEventsSheet) {
        addLeadJump('Terminations & Amendments', 'Open Terminations & Amendments Impact →', 'FFDC2626');
    }

    // Master Workbook Audit Control Panel on Lead Sheet (live cross-sheet PASS / CHECK verification)
    if (opts.leases.length > 0) {
        const chkStartRow = leadJumpRow + 1;
        leadSheet.getCell(`B${chkStartRow}`).value = 'Workbook Audit Checks (Auto-Verified)';
        leadSheet.getCell(`C${chkStartRow}`).value = 'Variance (INR)';
        leadSheet.getCell(`D${chkStartRow}`).value = 'Status';
        styleHeaderRow(leadSheet, chkStartRow, 2, 4, 'FF1E293B');

        let ckR = chkStartRow + 1;
        const addMasterCheck = (label: string, varianceFormula: string) => {
            const row = leadSheet.getRow(ckR++);
            row.getCell(2).value = label;
            row.getCell(3).value = { formula: varianceFormula, result: 0 } as any;
            row.getCell(3).numFmt = ACCT_NUM_FMT;
            row.getCell(4).value = { formula: `IF(ABS(C${row.number})<=0.01,"PASS","CHECK")`, result: 'PASS' } as any;
            row.getCell(4).alignment = { horizontal: 'center', vertical: 'middle' };
            row.getCell(4).font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FF047857' } };
            row.getCell(4).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFECFDF5' } };
        };
        addMasterCheck('Disclosures: ROU Roll-Forward vs. Balance Sheet (All 3 Cols)', `ABS('Disclosures (Ind AS 116)'!C${rCheckRow.number})+ABS('Disclosures (Ind AS 116)'!D${rCheckRow.number})+ABS('Disclosures (Ind AS 116)'!E${rCheckRow.number})`);
        addMasterCheck('Disclosures: Liability Recon vs. Balance Sheet (All 3 Cols)', `ABS('Disclosures (Ind AS 116)'!C${lCheckRow.number})+ABS('Disclosures (Ind AS 116)'!D${lCheckRow.number})+ABS('Disclosures (Ind AS 116)'!E${lCheckRow.number})`);
        if (sortedMonths.length > 0) {
            addMasterCheck('Consolidated Schedule vs. Lead Sheet (Interest & Dep.)', `ABS('Consolidated Schedule'!E${consCheckRowNum})+ABS('Consolidated Schedule'!I${consCheckRowNum})`);
        }
        if (fyCheckRowNum != null) {
            addMasterCheck('FY-by-FY Summary vs. Lead Sheet (Interest & Dep.)', `ABS('FY-by-FY Disclosures'!C${fyCheckRowNum})+ABS('FY-by-FY Disclosures'!D${fyCheckRowNum})`);
        }
        if (termJeCheckRowNum != null) {
            addMasterCheck('Terminations & Amendments: Journal Entry (Dr − Cr)', `'Terminations & Amendments'!F${termJeCheckRowNum}`);
        }
        applyTableBorders(leadSheet, chkStartRow, ckR - 1, 2, 4);
    }

    // Freeze exact header rows, remove gridlines, and apply uniform Calibri typography on ALL sheets
    const freezeMap = new Map<string, number>([
        ['Lead Sheet', 4],
        ['Consolidated Schedule', 5],
        ['Disclosures (Ind AS 116)', 4],
        ['Breakdown Schedules', 5],
        ['Ind AS 118 (IFRS 18)', 4],
        ['FY-by-FY Disclosures', 4],
        ['Terminations & Amendments', 5],
    ]);
    workbook.worksheets.forEach((ws, idx) => {
        if (idx >= 2 && idx < 2 + opts.leases.length) {
            freezeMap.set(ws.name, 10);
        }
    });
    applyWorkbookTypographyAndGridlines(workbook, freezeMap);

    const buffer = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buffer);
}

/**
 * Enterprise Compact Mode (>150 leases up to 5,000 leases):
 * Avoids Excel tab limits & Node memory spikes by producing a clean 3-sheet workbook:
 *  1. Lead Sheet (all leases summary + totals)
 *  2. Disclosures (Ind AS 116) — powered by generateReportingSnapshot (Single Source of Truth)
 *  3. All_Lease_Schedules — unified tabular schedule across the entire portfolio
 */
async function generateCompactEnterprisePortfolioExcel(opts: PortfolioExportOptions): Promise<Uint8Array> {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools — Ind AS 116 / IFRS 16 Enterprise Engine';
    workbook.created = new Date();

    const reportingDateIso = formatIsoDateUTC(parseIsoDateUTC(opts.reportingDate));
    const taxRate = opts.taxRate ?? 25.0;
    const leasesForRep: LeaseForReporting[] = opts.leases.map((l, idx) => ({
        id: l.id || `LSE-${idx + 1}`,
        title: l.title,
        scope: l.scope || 'PROPERTY',
        status: l.status || 'ACTIVE',
        paymentFrequency: l.paymentFrequency || 'MONTHLY',
        paymentTiming: l.paymentTiming || 'END',
        termMonths: l.termMonths,
        monthlyPayment: l.monthlyPayment,
        discountRate: l.discountRate,
        initialLiability: l.initialLiability,
        initialROU: l.initialROU,
        commencementDate: l.commencementDate,
        endDate: l.endDate,
        taxRate,
        isExempt: Boolean(l.isExempt),
        exemptionType: l.exemptionType || 'NONE',
        terminationDate: l.terminationDate,
        terminationReason: l.terminationReason,
        terminationGainLoss: l.terminationGainLoss,
        modificationHistory: l.modificationHistory,
        schedule: l.schedule || [],
    }));
    const snapResult = generateReportingSnapshot(reportingDateIso, leasesForRep, opts.periodStartDate);
    const snap = snapResult.summary;

    // 1. Lead Sheet
    const leadSheet = workbook.addWorksheet('Lead Sheet', {
        properties: { tabColor: { argb: 'FF4F46E5' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    leadSheet.addRow([
        'Lease ID', 'Contract Title', 'Scope', 'Status', 'Commencement', 'Term (Mo)',
        'IBR (%)', 'Exempt?', 'Closing ROU', 'Closing Liability', 'Period Interest', 'Period Depreciation',
    ]);
    leadSheet.getRow(1).eachCell(c => {
        c.font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FFFFFFFF' } };
        c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });
    const byId = new Map(snapResult.leaseDetails.map(b => [b.id, b]));
    opts.leases.forEach((l, idx) => {
        const id = l.id || `LSE-${idx + 1}`;
        const b = byId.get(id);
        const row = leadSheet.addRow([
            sanitizeExcelText(id),
            sanitizeExcelText(l.title),
            l.scope || 'PROPERTY',
            l.status || 'ACTIVE',
            l.commencementDate ? formatDdMmYyyy(l.commencementDate) : '',
            l.termMonths,
            safeNum(l.discountRate) / 100,
            l.isExempt ? (l.exemptionType || 'EXEMPT') : 'No',
            b?.closingROU ?? 0,
            b?.closingLiability ?? 0,
            b?.interestForPeriod ?? 0,
            b?.depreciationForPeriod ?? 0,
        ]);
        row.getCell(7).numFmt = '0.00%';
        [9, 10, 11, 12].forEach(c => { row.getCell(c).numFmt = DISC_NUM_FMT; });
    });
    const lastLeadRow = opts.leases.length + 1;
    const totRow = leadSheet.addRow([
        'TOTAL', `${opts.leases.length} Leases`, '', '', '', '', '', '',
        { formula: `SUM(I2:I${lastLeadRow})`, result: snap.totalClosingROU },
        { formula: `SUM(J2:J${lastLeadRow})`, result: snap.totalClosingLiability },
        { formula: `SUM(K2:K${lastLeadRow})`, result: snap.totalInterestForPeriod },
        { formula: `SUM(L2:L${lastLeadRow})`, result: snap.totalDepreciationForPeriod },
    ]);
    totRow.eachCell((c, idx) => {
        c.font = { name: FONT_NAME, size: 10, bold: true };
        c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFF1F5F9' } };
        if (idx >= 9) c.numFmt = DISC_NUM_FMT;
    });

    // 2. Disclosures (Ind AS 116)
    const discSheet = workbook.addWorksheet('Disclosures (Ind AS 116)', {
        properties: { tabColor: { argb: 'FF0F172A' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    discSheet.addRow(['Statutory Disclosure Line Item', 'Amount (INR)', 'Ind AS 116 Reference']);
    discSheet.getRow(1).eachCell(c => {
        c.font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FFFFFFFF' } };
        c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });
    const discRows: Array<[string, number, string]> = [
        ['Right-of-Use (ROU) Assets — Closing Carrying Amount', snap.totalClosingROU, 'Ind AS 116.47 / Schedule III'],
        ['Total Lease Liabilities — Closing Carrying Amount', snap.totalClosingLiability, 'Ind AS 116.47 / Schedule III'],
        ['  Current Lease Liabilities (Due <= 12 Months)', snap.totalCurrentLeaseLiability, 'Schedule III'],
        ['  Non-Current Lease Liabilities (Due > 12 Months)', snap.totalNonCurrentLeaseLiability, 'Schedule III'],
        ['Interest Expense on Lease Liabilities', snap.totalInterestForPeriod, 'Ind AS 116.53(b)'],
        ['Depreciation Expense on ROU Assets', snap.totalDepreciationForPeriod, 'Ind AS 116.53(a)'],
        ['Short-Term Lease Expense (Exempt)', snap.totalShortTermLeaseExpense, 'Ind AS 116.53(c)'],
        ['Low-Value Lease Expense (Exempt)', snap.totalLowValueLeaseExpense, 'Ind AS 116.53(d)'],
        ['Gain / (Loss) on Early Lease Terminations', snap.totalGainLossOnTermination, 'Ind AS 116.46(a)'],
        ['Gain / (Loss) on Lease Modifications', snap.totalGainLossOnModification, 'Ind AS 116.46'],
        ['Total Cash Outflow for Leases', snap.cashFlowDisclosure.totalCashOutflowForLeases, 'Ind AS 116.53(g)'],
        ['Weighted-Average Incremental Borrowing Rate (%)', snap.weightedAverageDiscountRate, 'Ind AS 116.59'],
        ['Weighted-Average Remaining Lease Term (Years)', snap.weightedAverageRemainingTermYears, 'Ind AS 116.59'],
        ['Deferred Tax Asset / (Liability) — Net (Ind AS 12)', snap.netDeferredTax, 'Ind AS 12.22A'],
    ];
    discRows.forEach(([label, val, ref]) => {
        const r = discSheet.addRow([label, val, ref]);
        r.getCell(2).numFmt = DISC_NUM_FMT;
    });
    discSheet.getColumn(1).width = 52;
    discSheet.getColumn(2).width = 22;
    discSheet.getColumn(3).width = 30;

    // 3. All_Lease_Schedules (Unified flat schedule sheet)
    const schedSheet = workbook.addWorksheet('All_Lease_Schedules', {
        properties: { tabColor: { argb: 'FF10B981' } },
        pageSetup: CLEAN_PAGE_SETUP,
    });
    schedSheet.addRow([
        'Lease ID', 'Contract Title', 'Period', 'Date', 'Opening Liab', 'Payment',
        'Interest', 'Principal', 'Closing Liab', 'Opening ROU', 'Depreciation', 'Closing ROU', 'Exempt / Term Note',
    ]);
    schedSheet.getRow(1).eachCell(c => {
        c.font = { name: FONT_NAME, size: 10, bold: true, color: { argb: 'FFFFFFFF' } };
        c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF065F46' } };
    });
    opts.leases.forEach((l, idx) => {
        const id = sanitizeExcelText(l.id || `LSE-${idx + 1}`);
        const title = sanitizeExcelText(l.title);
        (l.schedule || []).forEach(r => {
            const pay = safeNum(r.payment);
            const intr = safeNum(r.interest);
            const princ = r.isTerminationRow ? safeNum(r.openingBalance) : Math.max(0, pay - intr);
            const note = r.isTerminationRow
                ? 'TERMINATED'
                : (r.isExemptExpense ? `EXEMPT (${l.exemptionType || 'SL'})` : '');
            const row = schedSheet.addRow([
                id, title, r.period, r.date ? formatDdMmYyyy(r.date) : '',
                safeNum(r.openingBalance), pay, intr, princ, safeNum(r.closingBalance),
                safeNum(r.openingRou), safeNum(r.depreciation), safeNum(r.closingRou), note,
            ]);
            for (let c = 5; c <= 12; c++) row.getCell(c).numFmt = ACCT_NUM_FMT;
        });
    });

    applyWorkbookTypographyAndGridlines(workbook, new Map([
        ['Lead Sheet', 1],
        ['Disclosures (Ind AS 116)', 1],
        ['All_Lease_Schedules', 1],
    ]));

    const buf = await workbook.xlsx.writeBuffer();
    return new Uint8Array(buf);
}
