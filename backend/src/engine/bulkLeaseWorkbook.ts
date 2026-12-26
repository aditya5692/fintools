import ExcelJS from 'exceljs';
import * as XLSX from 'xlsx';
import { addDaysUTC, addMonthsSafe, formatIsoDateUTC, isFlexibleDateString, normalizeDateToIso, parseIsoDateUTC } from '../helpers';

export interface ParsedBulkRentSlab {
    fromDate: string;
    toDate?: string;
    amount: number;
    label?: string;
}

export interface ParsedBulkLeaseRow {
    leaseId: string;
    contractReference: string;
    title: string;
    vendor: string;
    lessee?: string;
    scope: string;
    currency: string;
    possessionDate?: string;
    commencementDate: string;
    endDate?: string;
    leaseTermMonths?: number;
    paymentFrequency: string;
    paymentTiming: string;
    paymentDayOfMonth?: number;
    ibrType: string;
    rentScheduleMode?: string;
    monthlyPayment: number;
    initialDiscountRate: number;
    escalationRate: number;
    escalationFrequencyMonths: number;
    escalationFixedAmount: number;
    rentFreePeriods: number;
    securityDeposit: number;
    securityDepositRate?: number;
    advanceAdjustedPeriods: number;
    prepaidLeasePayments: number;
    initialDirectCosts: number;
    leaseIncentives: number;
    restorationCosts: number;
    restorationDiscountRate?: number;
    nonLeaseComponent: number;
    combineNonLeaseComponents: boolean;
    nonRecoverableGstRate: number;
    recoverableGstRate: number;
    tdsRate194I: number;
    extensionMonths: number;
    extensionReasonablyCertain: boolean;
    purchaseOptionPrice: number;
    purchaseOptionReasonablyCertain: boolean;
    ownershipTransfers: boolean;
    underlyingAssetUsefulLifeMonths?: number;
    residualValueGuarantee: number;
    terminationPenalty: number;
    applyShortTermExemption: boolean;
    applyLowValueExemption: boolean;
    underlyingAssetNewValue?: number;
    rentSlabs?: ParsedBulkRentSlab[];
    notes?: string;
}

export interface BulkLeaseParseResult {
    leases: ParsedBulkLeaseRow[];
    slabCount: number;
    warnings: string[];
}

function normalizeHeader(h: unknown): string {
    return String(h || '')
        .trim()
        .toLowerCase()
        .replace(/[^a-z0-9]/g, '');
}

function parseCleanNumber(v: unknown, fallback = 0): number {
    if (v == null || v === '') return fallback;
    if (typeof v === 'number') return Number.isFinite(v) ? v : fallback;
    const cleaned = String(v).replace(/[₹,\s%]/g, '').trim();
    if (!cleaned) return fallback;
    const n = Number(cleaned);
    return Number.isFinite(n) ? n : fallback;
}

function parseExcelDateValue(v: unknown): string {
    if (v == null || v === '') return '';
    if (v instanceof Date && !isNaN(v.getTime())) {
        const y = v.getUTCFullYear().toString().padStart(4, '0');
        const m = (v.getUTCMonth() + 1).toString().padStart(2, '0');
        const d = v.getUTCDate().toString().padStart(2, '0');
        return `${y}-${m}-${d}`;
    }
    if (typeof v === 'number' && v > 20000 && v < 80000) {
        // Excel serial date (days since 1899-12-30)
        const utcMs = Date.UTC(1899, 11, 30) + Math.round(v) * 86400000;
        const d = new Date(utcMs);
        const y = d.getUTCFullYear().toString().padStart(4, '0');
        const m = (d.getUTCMonth() + 1).toString().padStart(2, '0');
        const day = d.getUTCDate().toString().padStart(2, '0');
        return `${y}-${m}-${day}`;
    }
    const str = String(v).trim();
    if (!str) return '';
    if (isFlexibleDateString(str)) {
        return normalizeDateToIso(str);
    }
    return '';
}

function normalizeFrequency(v: unknown): string {
    const s = String(v || '').trim().toUpperCase().replace(/[^A-Z]/g, '');
    if (s.includes('QUART')) return 'QUARTERLY';
    if (s.includes('SEMI') || s.includes('HALF')) return 'SEMI_ANNUAL';
    if (s.includes('ANNU') || s.includes('YEAR')) return 'ANNUAL';
    return 'MONTHLY';
}

function normalizeTiming(v: unknown): string {
    const s = String(v || '').trim().toUpperCase();
    if (s.includes('BEGIN') || s.includes('ADV') || s.includes('START')) return 'BEGINNING';
    if (s.includes('MID')) return 'MID';
    if (s.includes('CUST')) return 'CUSTOM';
    return 'END';
}

function normalizeScope(v: unknown): string {
    const s = String(v || '').trim().toUpperCase();
    if (s.includes('VEH') || s.includes('CAR') || s.includes('FLEET')) return 'VEHICLE';
    if (s.includes('EQUIP') || s.includes('MACH') || s.includes('IT')) return 'EQUIPMENT';
    if (s.includes('OTHER')) return 'OTHER';
    return 'PROPERTY';
}

/**
 * Generates a 3-sheet Excel workbook (`Leases`, `Rent_Slabs`, `Instructions`)
 * designed for onboarding 50-500+ leases in one upload.
 */
export async function generateBulkLeaseTemplateExcel(): Promise<Uint8Array> {
    const wb = new ExcelJS.Workbook();
    wb.creator = 'Fintools — Ind AS 116 / IFRS 16 Platform';
    wb.created = new Date();

    // ─── Sheet 1: Leases ─────────────────────────────────────────────────────
    const leasesSheet = wb.addWorksheet('Leases', {
        properties: { tabColor: { argb: 'FF4F46E5' } },
    });
    leasesSheet.columns = [
        { header: 'Lease_ID', key: 'leaseId', width: 14 },
        { header: 'Contract_Reference', key: 'contractRef', width: 18 },
        { header: 'Title*', key: 'title', width: 32 },
        { header: 'Vendor', key: 'vendor', width: 24 },
        { header: 'Lessee', key: 'lessee', width: 22 },
        { header: 'Asset_Scope', key: 'scope', width: 14 },
        { header: 'Currency', key: 'currency', width: 11 },
        { header: 'Possession_Date', key: 'possessionDate', width: 16 },
        { header: 'Start_Date*', key: 'startDate', width: 15 },
        { header: 'End_Date', key: 'endDate', width: 15 },
        { header: 'Lease_Term_Months', key: 'termMonths', width: 18 },
        { header: 'Payment_Frequency', key: 'frequency', width: 18 },
        { header: 'Payment_Timing', key: 'timing', width: 16 },
        { header: 'Payment_Day_Of_Month', key: 'paymentDay', width: 22 },
        { header: 'IBR_Type', key: 'ibrType', width: 16 },
        { header: 'Rent_Schedule_Mode', key: 'rentMode', width: 20 },
        { header: 'Base_Rent_INR*', key: 'rent', width: 16 },
        { header: 'Discount_Rate_Pct*', key: 'rate', width: 18 },
        { header: 'Escalation_Pct', key: 'escPct', width: 15 },
        { header: 'Escalation_Freq_Months', key: 'escFreq', width: 22 },
        { header: 'Rent_Free_Periods', key: 'rentFree', width: 18 },
        { header: 'Security_Deposit_INR', key: 'deposit', width: 20 },
        { header: 'Deposit_Market_Rate_Pct', key: 'depositRate', width: 22 },
        { header: 'Advance_Adjusted_Periods', key: 'advAdj', width: 24 },
        { header: 'Prepaid_Lease_Payments_INR', key: 'prepaid', width: 24 },
        { header: 'Initial_Direct_Costs_INR', key: 'idc', width: 22 },
        { header: 'Lease_Incentives_INR', key: 'incentives', width: 20 },
        { header: 'Restoration_Cost_INR', key: 'restoration', width: 20 },
        { header: 'Restoration_Discount_Rate_Pct', key: 'restorationRate', width: 26 },
        { header: 'Non_Lease_CAM_INR', key: 'cam', width: 18 },
        { header: 'Combine_Non_Lease_Components', key: 'combineCam', width: 26 },
        { header: 'Blocked_GST_Pct', key: 'blockedGst', width: 16 },
        { header: 'Recoverable_GST_Pct', key: 'recGst', width: 20 },
        { header: 'TDS_194I_Pct', key: 'tds194I', width: 14 },
        { header: 'Extension_Months', key: 'extMonths', width: 18 },
        { header: 'Extension_Reasonably_Certain', key: 'extCertain', width: 26 },
        { header: 'Purchase_Option_Price_INR', key: 'poPrice', width: 24 },
        { header: 'Purchase_Option_Certain', key: 'poCertain', width: 22 },
        { header: 'Ownership_Transfers', key: 'ownershipTransfers', width: 20 },
        { header: 'Useful_Life_Months', key: 'usefulLife', width: 18 },
        { header: 'Residual_Value_Guarantee_INR', key: 'rvg', width: 26 },
        { header: 'Short_Term_Exemption', key: 'shortTerm', width: 20 },
        { header: 'Low_Value_Exemption', key: 'lowValue', width: 20 },
        { header: 'Notes', key: 'notes', width: 32 },
    ];
    leasesSheet.getRow(1).eachCell((cell, colNumber) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        // Color-code header bands: Navy = Core (1–18), Slate Blue = Escalation/Deposit/ROU Adjustments (19–29), Teal = Tax/Options/Exemptions (30–44)
        const bgArgb = colNumber <= 18
            ? 'FF0F172A'
            : (colNumber <= 29 ? 'FF1E3A8A' : 'FF115E59');
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: bgArgb } };
    });

    leasesSheet.addRows([
        {
            leaseId: 'LSE-001',
            contractRef: 'AGR-2019-01',
            title: 'Multi-Slab Office (2019-2027)',
            vendor: 'Commercial Landlord Pvt Ltd',
            lessee: '',
            scope: 'PROPERTY',
            currency: 'INR',
            possessionDate: '',
            startDate: '01-04-2019',
            endDate: '31-12-2027',
            termMonths: 105,
            frequency: 'MONTHLY',
            timing: 'BEGINNING',
            paymentDay: '',
            ibrType: 'ANNUALISED',
            rentMode: 'CUSTOM_SLABS',
            rent: 139475,
            rate: 8,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            depositRate: '',
            advAdj: 0,
            prepaid: 0,
            idc: 0,
            incentives: 0,
            restoration: 0,
            restorationRate: '',
            cam: 0,
            combineCam: 'FALSE',
            blockedGst: 0,
            recGst: 18,
            tds194I: 10,
            extMonths: 0,
            extCertain: 'FALSE',
            poPrice: 0,
            poCertain: 'FALSE',
            ownershipTransfers: 'FALSE',
            usefulLife: '',
            rvg: 0,
            shortTerm: 'FALSE',
            lowValue: 'FALSE',
            notes: 'Uses custom slabs in Rent_Slabs sheet',
        },
        {
            leaseId: 'LSE-002',
            contractRef: 'AGR-2025-02',
            title: 'Mumbai Central Warehouse',
            vendor: 'Apex Logistics Parks',
            lessee: '',
            scope: 'PROPERTY',
            currency: 'INR',
            possessionDate: '',
            startDate: '01-04-2025',
            endDate: '31-03-2028',
            termMonths: 36,
            frequency: 'MONTHLY',
            timing: 'END',
            paymentDay: '',
            ibrType: 'ANNUALISED',
            rentMode: 'PERCENT_ESCALATION',
            rent: 250000,
            rate: 9.25,
            escPct: 5,
            escFreq: 12,
            rentFree: 2,
            deposit: 500000,
            depositRate: 8.5,
            advAdj: 0,
            prepaid: 0,
            idc: 25000,
            incentives: 0,
            restoration: 100000,
            restorationRate: 7.5,
            cam: 0,
            combineCam: 'FALSE',
            blockedGst: 0,
            recGst: 18,
            tds194I: 10,
            extMonths: 0,
            extCertain: 'FALSE',
            poPrice: 0,
            poCertain: 'FALSE',
            ownershipTransfers: 'FALSE',
            usefulLife: '',
            rvg: 0,
            shortTerm: 'FALSE',
            lowValue: 'FALSE',
            notes: 'Standard annual 5% escalation',
        },
        {
            leaseId: 'LSE-003',
            contractRef: 'AGR-2025-03',
            title: 'Executive Fleet Vehicle 01',
            vendor: 'Prime Fleet Leasing',
            lessee: '',
            scope: 'VEHICLE',
            currency: 'INR',
            possessionDate: '',
            startDate: '01-06-2025',
            endDate: '31-05-2029',
            termMonths: 48,
            frequency: 'MONTHLY',
            timing: 'BEGINNING',
            paymentDay: '',
            ibrType: 'ANNUALISED',
            rentMode: 'FIXED',
            rent: 45000,
            rate: 8.5,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            depositRate: '',
            advAdj: 0,
            prepaid: 0,
            idc: 0,
            incentives: 0,
            restoration: 0,
            restorationRate: '',
            cam: 0,
            combineCam: 'FALSE',
            blockedGst: 0,
            recGst: 18,
            tds194I: 2,
            extMonths: 0,
            extCertain: 'FALSE',
            poPrice: 0,
            poCertain: 'FALSE',
            ownershipTransfers: 'FALSE',
            usefulLife: '',
            rvg: 0,
            shortTerm: 'FALSE',
            lowValue: 'FALSE',
            notes: 'Fixed rent paid in advance',
        },
        {
            leaseId: 'LSE-004',
            contractRef: 'AGR-2026-04',
            title: 'Pune Guest House (Short-Term Exempt)',
            vendor: 'Skyline Residency LLP',
            lessee: '',
            scope: 'PROPERTY',
            currency: 'INR',
            possessionDate: '',
            startDate: '01-04-2026',
            endDate: '28-02-2027',
            termMonths: 11,
            frequency: 'MONTHLY',
            timing: 'END',
            paymentDay: '',
            ibrType: 'ANNUALISED',
            rentMode: 'FIXED',
            rent: 35000,
            rate: 8.5,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            depositRate: '',
            advAdj: 0,
            prepaid: 0,
            idc: 0,
            incentives: 0,
            restoration: 0,
            restorationRate: '',
            cam: 0,
            combineCam: 'FALSE',
            blockedGst: 0,
            recGst: 0,
            tds194I: 0,
            extMonths: 0,
            extCertain: 'FALSE',
            poPrice: 0,
            poCertain: 'FALSE',
            ownershipTransfers: 'FALSE',
            usefulLife: '',
            rvg: 0,
            shortTerm: 'TRUE',
            lowValue: 'FALSE',
            notes: 'Ind AS 116.5 Short-Term Exemption (<=12m, straight-line expense)',
        },
        {
            leaseId: 'LSE-005',
            contractRef: 'AGR-2026-05',
            title: 'Office Printer & Coffee Machine (Low-Value)',
            vendor: 'TechRent Solutions',
            lessee: '',
            scope: 'EQUIPMENT',
            currency: 'INR',
            possessionDate: '',
            startDate: '01-04-2026',
            endDate: '31-03-2029',
            termMonths: 36,
            frequency: 'MONTHLY',
            timing: 'END',
            paymentDay: '',
            ibrType: 'ANNUALISED',
            rentMode: 'FIXED',
            rent: 8500,
            rate: 8.5,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            depositRate: '',
            advAdj: 0,
            prepaid: 0,
            idc: 0,
            incentives: 0,
            restoration: 0,
            restorationRate: '',
            cam: 0,
            combineCam: 'FALSE',
            blockedGst: 0,
            recGst: 18,
            tds194I: 2,
            extMonths: 0,
            extCertain: 'FALSE',
            poPrice: 0,
            poCertain: 'FALSE',
            ownershipTransfers: 'FALSE',
            usefulLife: '',
            rvg: 0,
            shortTerm: 'FALSE',
            lowValue: 'TRUE',
            notes: 'Ind AS 116.5 Low-Value Exemption (straight-line expense)',
        },
    ]);

    // Add Excel data-validation dropdowns dynamically by column key (rows 2..501)
    const addListValidationByKey = (colKey: string, formula: string) => {
        const colIdx = leasesSheet.columns.findIndex((c) => c.key === colKey);
        if (colIdx < 0) return;
        const colLetter = leasesSheet.getColumn(colIdx + 1).letter;
        for (let r = 2; r <= 501; r++) {
            leasesSheet.getCell(`${colLetter}${r}`).dataValidation = {
                type: 'list',
                allowBlank: true,
                formulae: [formula],
            };
        }
    };
    addListValidationByKey('scope', '"PROPERTY,VEHICLE,EQUIPMENT,OTHER"');
    addListValidationByKey('currency', '"INR,USD,EUR,GBP,AED,SGD"');
    addListValidationByKey('frequency', '"MONTHLY,QUARTERLY,SEMI_ANNUAL,ANNUAL"');
    addListValidationByKey('timing', '"END,BEGINNING,MID,CUSTOM"');
    addListValidationByKey('ibrType', '"ANNUALISED,PERIOD_SPECIFIC"');
    addListValidationByKey('rentMode', '"FIXED,PERCENT_ESCALATION,CUSTOM_SLABS"');
    ['combineCam', 'extCertain', 'poCertain', 'ownershipTransfers', 'shortTerm', 'lowValue'].forEach((k) =>
        addListValidationByKey(k, '"TRUE,FALSE"')
    );

    // ─── Sheet 2: Rent_Slabs ─────────────────────────────────────────────────
    const slabsSheet = wb.addWorksheet('Rent_Slabs', {
        properties: { tabColor: { argb: 'FF10B981' } },
    });
    slabsSheet.columns = [
        { header: 'Lease_ID', key: 'leaseId', width: 14 },
        { header: 'From_Date', key: 'fromDate', width: 16 },
        { header: 'Months', key: 'months', width: 10 },
        { header: 'To_Date', key: 'toDate', width: 16 },
        { header: 'Rent_Amount_INR', key: 'amount', width: 18 },
        { header: 'Remark', key: 'remark', width: 32 },
    ];
    slabsSheet.getRow(1).eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF065F46' } };
    });

    slabsSheet.addRows([
        { leaseId: 'LSE-001', fromDate: '01-04-2019', months: 31, toDate: '31-10-2021', amount: 139475, remark: 'Base Rent (31 months)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2021', months: 24, toDate: '31-10-2023', amount: 160396, remark: '1st Escalation (+15% rounded)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2023', months: 24, toDate: '31-10-2025', amount: 184456, remark: '2nd Escalation (+15% rounded)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2025', months: 26, toDate: '31-12-2027', amount: 212124, remark: 'Final Slab (last pay 01-12-2027)' },
    ]);

    // ─── Sheet 3: Instructions ───────────────────────────────────────────────
    const infoSheet = wb.addWorksheet('Instructions', {
        properties: { tabColor: { argb: 'FFF59E0B' } },
    });
    infoSheet.columns = [
        { header: 'Field / Concept', key: 'topic', width: 28 },
        { header: 'How to Fill (Plain English)', key: 'guide', width: 82 },
    ];
    infoSheet.getRow(1).eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF92400E' } };
    });
    infoSheet.addRows([
        { topic: 'Dates Format', guide: 'Enter dates as DD-MM-YYYY (e.g. 01-04-2019, 31-12-2027). Excel date cells and YYYY-MM-DD are also accepted.' },
        { topic: 'Payment_Timing', guide: 'BEGINNING (In Advance), END (In Arrears), MID (Mid-Period), or CUSTOM (also fill Payment_Day_Of_Month 1–31).' },
        { topic: 'Payment_Frequency', guide: 'MONTHLY, QUARTERLY, SEMI_ANNUAL (Half-Yearly), or ANNUAL (Yearly).' },
        { topic: 'IBR_Type', guide: 'ANNUALISED (standard effective annual rate) or PERIOD_SPECIFIC (rate already per payment period).' },
        { topic: 'Rent_Schedule_Mode', guide: 'FIXED, PERCENT_ESCALATION (uses Escalation_Pct & Escalation_Freq_Months), or CUSTOM_SLABS (uses Sheet 2 Rent_Slabs).' },
        { topic: 'Custom Rent Slabs (Sheet 2)', guide: 'Columns: Lease_ID, From_Date, Months, To_Date, Rent_Amount_INR, Remark. Link using exact Lease_ID from Sheet 1.' },
        { topic: 'Rent-Free Holidays', guide: 'Enter Rent_Free_Periods on Sheet 1, or set Rent_Amount_INR = 0 on Sheet 2 for mid-lease rent-free periods.' },
        { topic: 'Prepaid vs Advance_Adjusted', guide: 'Prepaid_Lease_Payments_INR = upfront payment capitalized to ROU. Advance_Adjusted_Periods = final N periods offset to ₹0.' },
        { topic: 'Deposit & Restoration Rates', guide: 'Deposit_Market_Rate_Pct (Ind AS 109) and Restoration_Discount_Rate_Pct (Ind AS 37). Leave blank to default to Discount_Rate_Pct.' },
        { topic: 'Options & Useful Life', guide: 'Extension_Months / Extension_Reasonably_Certain, Purchase_Option_Price_INR / Certain, Ownership_Transfers, Useful_Life_Months (Ind AS 116.32), Residual_Value_Guarantee_INR.' },
        { topic: 'Tax & GST Columns', guide: 'Non_Lease_CAM_INR, Combine_Non_Lease_Components (TRUE/FALSE), Blocked_GST_Pct, Recoverable_GST_Pct (default 18), TDS_194I_Pct (default 10).' },
        { topic: 'Exemptions', guide: 'Short_Term_Exemption (≤12m, no purchase option) and Low_Value_Exemption (TRUE/FALSE).' },
        { topic: 'Batch Limit', guide: 'Up to 500 leases per upload. Delete the 3 sample rows and paste your own portfolio.' },
    ]);

    wb.worksheets.forEach((ws) => {
        ws.views = [{ state: 'frozen', ySplit: 1 }];
    });

    const buf = await wb.xlsx.writeBuffer();
    return new Uint8Array(buf);
}

/**
 * Parses a 2-sheet Excel workbook (.xlsx/.xls) or CSV into validated lease payloads
 * with linked date-wise `rentSlabs` ready for `/api/leases/bulk-calculate`.
 */
export async function parseBulkLeaseWorkbook(
    fileName: string,
    fileBase64?: string,
    csvText?: string
): Promise<BulkLeaseParseResult> {
    let wb: XLSX.WorkBook;
    if (fileBase64 && fileBase64.trim().length > 0) {
        const buf = Buffer.from(fileBase64, 'base64');
        // Keep cellDates: false so Excel date serials convert via pure UTC without local-timezone -1 day shifts
        wb = XLSX.read(buf, { type: 'buffer', cellDates: false });
    } else if (csvText && csvText.trim().length > 0) {
        wb = XLSX.read(csvText, { type: 'string', cellDates: false });
    } else {
        throw new Error('No Excel or CSV file content provided.');
    }

    const sheetNames = wb.SheetNames;
    if (!sheetNames.length) {
        throw new Error('Uploaded file has no worksheets.');
    }

    const leaseSheetName =
        sheetNames.find((n) => normalizeHeader(n).includes('lease')) || sheetNames[0];
    const slabSheetName = sheetNames.find((n) => {
        const k = normalizeHeader(n);
        return k.includes('slab') || k.includes('escalation') || k.includes('schedule');
    });

    const warnings: string[] = [];

    // 1. Parse optional Rent_Slabs sheet first
    const slabsByLeaseId = new Map<string, ParsedBulkRentSlab[]>();
    let totalSlabCount = 0;

    if (slabSheetName && slabSheetName !== leaseSheetName) {
        const slabRows = XLSX.utils.sheet_to_json<Record<string, unknown>>(wb.Sheets[slabSheetName], {
            defval: '',
        });
        slabRows.forEach((rawRow, idx) => {
            const norm: Record<string, unknown> = {};
            for (const [k, v] of Object.entries(rawRow)) {
                norm[normalizeHeader(k)] = v;
            }
            const idKey = String(norm.leaseid || norm.contractreference || norm.id || '').trim().toUpperCase();
            const fromDate = parseExcelDateValue(norm.fromdate || norm.startdate || norm.from);
            const months = Math.round(parseCleanNumber(norm.months ?? norm.durationmonths ?? norm.tenure, 0));
            let toDate = parseExcelDateValue(norm.todate || norm.enddate || norm.to);
            if (!toDate && fromDate && months > 0) {
                const startObj = parseIsoDateUTC(fromDate);
                toDate = formatIsoDateUTC(addDaysUTC(addMonthsSafe(startObj, months), -1));
            }
            const amount = parseCleanNumber(norm.rentamountinr ?? norm.rentamount ?? norm.amount ?? norm.rent, -1);
            const label = String(norm.remark || norm.label || norm.notes || '').trim();

            if (!idKey && !fromDate) return; // blank row
            if (!idKey) {
                warnings.push(`Rent_Slabs row ${idx + 2}: missing Lease_ID — skipped.`);
                return;
            }
            if (!fromDate) {
                warnings.push(`Rent_Slabs row ${idx + 2} (${idKey}): invalid From_Date — skipped.`);
                return;
            }
            if (amount < 0) {
                warnings.push(`Rent_Slabs row ${idx + 2} (${idKey}): invalid Rent_Amount_INR — skipped.`);
                return;
            }

            const list = slabsByLeaseId.get(idKey) || [];
            list.push({
                fromDate,
                ...(toDate ? { toDate } : {}),
                amount,
                ...(label ? { label } : {}),
            });
            slabsByLeaseId.set(idKey, list);
            totalSlabCount += 1;
        });
    }

    // 2. Parse primary Leases sheet
    const rawLeaseRows = XLSX.utils.sheet_to_json<Record<string, unknown>>(wb.Sheets[leaseSheetName], {
        defval: '',
    });
    const leases: ParsedBulkLeaseRow[] = [];
    const matchedLeaseIds = new Set<string>();

    rawLeaseRows.forEach((rawRow, idx) => {
        const norm: Record<string, unknown> = {};
        for (const [k, v] of Object.entries(rawRow)) {
            norm[normalizeHeader(k)] = v;
        }
        const title = String(norm.title || norm.leasename || norm.contracttitle || norm.name || '').trim();
        const leaseId = String(norm.leaseid || norm.contractreference || norm.ref || `LSE-${String(idx + 1).padStart(3, '0')}`).trim();
        if (!title) return; // skip empty trailing rows

        const startDate = parseExcelDateValue(norm.startdate || norm.commencementdate || norm.fromdate);
        const possessionDate = parseExcelDateValue(norm.possessiondate || norm.handoverdate || norm.fitoutdate);
        const endDate = parseExcelDateValue(norm.enddate || norm.todate || norm.expirydate);
        const termMonths = Math.round(parseCleanNumber(norm.leasetermmonths || norm.termmonths || norm.tenuremonths || norm.months, 0));

        if (!startDate) {
            warnings.push(`Row ${idx + 2} (${title}): Start_Date missing or invalid — defaulted to today.`);
        }

        const idKey = leaseId.toUpperCase();
        const linkedSlabs = slabsByLeaseId.get(idKey);
        if (linkedSlabs && linkedSlabs.length > 0) {
            linkedSlabs.sort((a, b) => a.fromDate.localeCompare(b.fromDate));
            // Auto-close any slab missing To_Date right before the next slab's From_Date
            for (let sIdx = 0; sIdx < linkedSlabs.length - 1; sIdx++) {
                if (!linkedSlabs[sIdx].toDate) {
                    const nextStart = parseIsoDateUTC(linkedSlabs[sIdx + 1].fromDate);
                    linkedSlabs[sIdx].toDate = formatIsoDateUTC(addDaysUTC(nextStart, -1));
                }
            }
            matchedLeaseIds.add(idKey);
        }

        const baseRent = parseCleanNumber(
            norm.baserentinr ?? norm.monthlypayment ?? norm.rent ?? norm.periodicpayment ?? norm.baserent,
            linkedSlabs && linkedSlabs.length > 0 ? linkedSlabs[0].amount : 0
        );

        const toBool = (v: unknown) => {
            const s = String(v ?? '').trim().toUpperCase();
            return s === 'TRUE' || s === 'YES' || s === 'Y' || s === '1';
        };
        const optPosNum = (v: unknown): number | undefined => {
            const n = parseCleanNumber(v, 0);
            return n > 0 ? n : undefined;
        };

        leases.push({
            leaseId,
            contractReference: String(norm.contractreference || norm.ref || leaseId).trim(),
            title,
            vendor: String(norm.vendor || norm.lessor || norm.landlord || '').trim(),
            ...(String(norm.lessee || norm.entity || '').trim() ? { lessee: String(norm.lessee || norm.entity || '').trim() } : {}),
            scope: normalizeScope(norm.assetscope || norm.scope || norm.assetclass),
            currency: String(norm.currency || 'INR').trim().toUpperCase() || 'INR',
            ...(possessionDate ? { possessionDate } : {}),
            commencementDate: startDate || new Date().toISOString().split('T')[0],
            ...(endDate ? { endDate } : {}),
            ...(termMonths > 0 ? { leaseTermMonths: termMonths } : {}),
            paymentFrequency: normalizeFrequency(norm.paymentfrequency || norm.frequency),
            paymentTiming: normalizeTiming(norm.paymenttiming || norm.timing),
            ...(optPosNum(norm.paymentdayofmonth) ? { paymentDayOfMonth: Math.min(31, Math.round(optPosNum(norm.paymentdayofmonth)!)) } : {}),
            ibrType: String(norm.ibrtype || 'ANNUALISED').trim().toUpperCase() === 'PERIOD_SPECIFIC'
                ? 'PERIOD_SPECIFIC'
                : 'ANNUALISED',
            rentScheduleMode: String(norm.rentschedulemode || (linkedSlabs && linkedSlabs.length > 0 ? 'CUSTOM_SLABS' : (parseCleanNumber(norm.escalationpct ?? norm.escalationrate, 0) > 0 ? 'PERCENT_ESCALATION' : 'FIXED'))).trim().toUpperCase(),
            monthlyPayment: baseRent,
            initialDiscountRate: parseCleanNumber(
                norm.discountratepct ?? norm.initialdiscountrate ?? norm.ibr ?? norm.discountrate,
                8.5
            ),
            escalationRate: parseCleanNumber(norm.escalationpct ?? norm.escalationrate, 0),
            escalationFrequencyMonths: Math.max(
                1,
                Math.round(parseCleanNumber(norm.escalationfreqmonths ?? norm.escalationfrequencymonths, 12))
            ),
            escalationFixedAmount: parseCleanNumber(norm.escalationfixedamount ?? norm.fixedescalationinr, 0),
            rentFreePeriods: Math.max(0, Math.round(parseCleanNumber(norm.rentfreeperiods ?? norm.rentfree, 0))),
            securityDeposit: parseCleanNumber(norm.securitydepositinr ?? norm.securitydeposit, 0),
            ...(optPosNum(norm.depositmarketratepct ?? norm.securitydepositrate) ? { securityDepositRate: optPosNum(norm.depositmarketratepct ?? norm.securitydepositrate) } : {}),
            advanceAdjustedPeriods: Math.max(
                0,
                Math.round(parseCleanNumber(norm.advanceadjustedperiods ?? norm.advanceadjusted, 0))
            ),
            prepaidLeasePayments: parseCleanNumber(norm.prepaidleasepaymentsinr ?? norm.prepaidleasepayments ?? norm.prepaidrent, 0),
            initialDirectCosts: parseCleanNumber(norm.initialdirectcostsinr ?? norm.initialdirectcosts, 0),
            leaseIncentives: parseCleanNumber(norm.leaseincentivesinr ?? norm.leaseincentives, 0),
            restorationCosts: parseCleanNumber(norm.restorationcostinr ?? norm.restorationcosts, 0),
            ...(optPosNum(norm.restorationdiscountratepct ?? norm.restorationdiscountrate) ? { restorationDiscountRate: optPosNum(norm.restorationdiscountratepct ?? norm.restorationdiscountrate) } : {}),
            nonLeaseComponent: parseCleanNumber(norm.nonleasecaminr ?? norm.nonleasecomponent ?? norm.cam, 0),
            combineNonLeaseComponents: toBool(norm.combinenonleasecomponents),
            nonRecoverableGstRate: parseCleanNumber(norm.blockedgstpct ?? norm.nonrecoverablegstrate, 0),
            recoverableGstRate: parseCleanNumber(norm.recoverablegstpct ?? norm.recoverablegstrate, 18),
            tdsRate194I: parseCleanNumber(norm.tds194ipct ?? norm.tdsrate194i, 10),
            extensionMonths: Math.max(0, Math.round(parseCleanNumber(norm.extensionmonths, 0))),
            extensionReasonablyCertain: toBool(norm.extensionreasonablycertain),
            purchaseOptionPrice: parseCleanNumber(norm.purchaseoptionpriceinr ?? norm.purchaseoptionprice, 0),
            purchaseOptionReasonablyCertain: toBool(norm.purchaseoptioncertain ?? norm.purchaseoptionreasonablycertain),
            ownershipTransfers: toBool(norm.ownershiptransfers),
            ...(optPosNum(norm.usefullifemonths ?? norm.underlyingassetusefullifemonths) ? { underlyingAssetUsefulLifeMonths: Math.round(optPosNum(norm.usefullifemonths ?? norm.underlyingassetusefullifemonths)!) } : {}),
            residualValueGuarantee: parseCleanNumber(norm.residualvalueguaranteeinr ?? norm.residualvalueguarantee, 0),
            terminationPenalty: parseCleanNumber(norm.terminationpenaltyinr ?? norm.terminationpenalty, 0),
            applyShortTermExemption: toBool(norm.shorttermexemption ?? norm.applyshorttermexemption),
            applyLowValueExemption: toBool(norm.lowvalueexemption ?? norm.applylowvalueexemption),
            ...(optPosNum(norm.underlyingassetnewvalue ?? norm.assetnewvalueusd) ? { underlyingAssetNewValue: optPosNum(norm.underlyingassetnewvalue ?? norm.assetnewvalueusd) } : {}),
            ...(linkedSlabs && linkedSlabs.length > 0 ? { rentSlabs: linkedSlabs } : {}),
            notes: String(norm.notes || '').trim(),
        });
    });

    for (const slabLeaseId of slabsByLeaseId.keys()) {
        if (!matchedLeaseIds.has(slabLeaseId)) {
            warnings.push(`Rent_Slabs contains Lease_ID "${slabLeaseId}" which was not found in the Leases sheet.`);
        }
    }

    if (leases.length === 0) {
        throw new Error(`No valid lease rows found in "${fileName}". Ensure the Leases sheet has a Title column.`);
    }

    return {
        leases,
        slabCount: totalSlabCount,
        warnings,
    };
}
