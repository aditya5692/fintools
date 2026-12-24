import ExcelJS from 'exceljs';
import * as XLSX from 'xlsx';
import { isFlexibleDateString, normalizeDateToIso } from '../helpers';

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
    scope: string;
    commencementDate: string;
    endDate?: string;
    leaseTermMonths?: number;
    paymentFrequency: string;
    paymentTiming: string;
    ibrType: string;
    monthlyPayment: number;
    initialDiscountRate: number;
    escalationRate: number;
    escalationFrequencyMonths: number;
    rentFreePeriods: number;
    securityDeposit: number;
    advanceAdjustedPeriods: number;
    initialDirectCosts: number;
    leaseIncentives: number;
    restorationCosts: number;
    nonLeaseComponent: number;
    nonRecoverableGstRate: number;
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
        { header: 'Title', key: 'title', width: 32 },
        { header: 'Vendor', key: 'vendor', width: 24 },
        { header: 'Asset_Scope', key: 'scope', width: 14 },
        { header: 'Start_Date', key: 'startDate', width: 15 },
        { header: 'End_Date', key: 'endDate', width: 15 },
        { header: 'Payment_Frequency', key: 'frequency', width: 18 },
        { header: 'Payment_Timing', key: 'timing', width: 16 },
        { header: 'Base_Rent_INR', key: 'rent', width: 16 },
        { header: 'Discount_Rate_Pct', key: 'rate', width: 18 },
        { header: 'Escalation_Pct', key: 'escPct', width: 15 },
        { header: 'Escalation_Freq_Months', key: 'escFreq', width: 22 },
        { header: 'Rent_Free_Periods', key: 'rentFree', width: 18 },
        { header: 'Security_Deposit_INR', key: 'deposit', width: 20 },
        { header: 'Advance_Adjusted_Periods', key: 'advAdj', width: 24 },
        { header: 'Initial_Direct_Costs_INR', key: 'idc', width: 22 },
        { header: 'Restoration_Cost_INR', key: 'restoration', width: 20 },
        { header: 'Non_Lease_CAM_INR', key: 'cam', width: 18 },
        { header: 'Blocked_GST_Pct', key: 'blockedGst', width: 16 },
        { header: 'Notes', key: 'notes', width: 30 },
    ];
    leasesSheet.getRow(1).eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0F172A' } };
    });

    leasesSheet.addRows([
        {
            leaseId: 'LSE-001',
            title: 'Multi-Slab Office (2019-2027)',
            vendor: 'Commercial Landlord Pvt Ltd',
            scope: 'PROPERTY',
            startDate: '01-04-2019',
            endDate: '31-12-2027',
            frequency: 'MONTHLY',
            timing: 'BEGINNING',
            rent: 139475,
            rate: 8,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            advAdj: 0,
            idc: 0,
            restoration: 0,
            cam: 0,
            blockedGst: 0,
            notes: 'Uses custom slabs in Rent_Slabs sheet',
        },
        {
            leaseId: 'LSE-002',
            title: 'Mumbai Central Warehouse',
            vendor: 'Apex Logistics Parks',
            scope: 'PROPERTY',
            startDate: '01-04-2025',
            endDate: '31-03-2028',
            frequency: 'MONTHLY',
            timing: 'END',
            rent: 250000,
            rate: 9.25,
            escPct: 5,
            escFreq: 12,
            rentFree: 2,
            deposit: 500000,
            advAdj: 0,
            idc: 25000,
            restoration: 100000,
            cam: 0,
            blockedGst: 0,
            notes: 'Standard annual 5% escalation',
        },
        {
            leaseId: 'LSE-003',
            title: 'Executive Fleet Vehicle 01',
            vendor: 'Prime Fleet Leasing',
            scope: 'VEHICLE',
            startDate: '01-06-2025',
            endDate: '31-05-2029',
            frequency: 'MONTHLY',
            timing: 'BEGINNING',
            rent: 45000,
            rate: 8.5,
            escPct: 0,
            escFreq: 12,
            rentFree: 0,
            deposit: 0,
            advAdj: 0,
            idc: 0,
            restoration: 0,
            cam: 0,
            blockedGst: 0,
            notes: 'Fixed rent paid in advance',
        },
    ]);

    // ─── Sheet 2: Rent_Slabs ─────────────────────────────────────────────────
    const slabsSheet = wb.addWorksheet('Rent_Slabs', {
        properties: { tabColor: { argb: 'FF10B981' } },
    });
    slabsSheet.columns = [
        { header: 'Lease_ID', key: 'leaseId', width: 14 },
        { header: 'From_Date', key: 'fromDate', width: 16 },
        { header: 'To_Date', key: 'toDate', width: 16 },
        { header: 'Rent_Amount_INR', key: 'amount', width: 18 },
        { header: 'Remark', key: 'remark', width: 32 },
    ];
    slabsSheet.getRow(1).eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF065F46' } };
    });

    slabsSheet.addRows([
        { leaseId: 'LSE-001', fromDate: '01-04-2019', toDate: '31-10-2021', amount: 139475, remark: 'Base Rent (31 months)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2021', toDate: '31-10-2023', amount: 160396, remark: '1st Escalation (+15% rounded)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2023', toDate: '31-10-2025', amount: 184456, remark: '2nd Escalation (+15% rounded)' },
        { leaseId: 'LSE-001', fromDate: '01-11-2025', toDate: '31-12-2027', amount: 212124, remark: 'Final Slab (last pay 01-12-2027)' },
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
        { topic: 'Payment_Timing', guide: 'BEGINNING (or "In Advance") = paid at start of month/quarter (e.g. 1st). END (or "In Arrears") = paid at end of period.' },
        { topic: 'Payment_Frequency', guide: 'MONTHLY, QUARTERLY, SEMI_ANNUAL (Half-Yearly), or ANNUAL (Yearly).' },
        { topic: 'Custom Rent Slabs (Sheet 2)', guide: 'Only needed for leases with irregular escalation dates, deed-rounded rupee amounts, or mid-lease rent-free holidays. Link rows using the exact same Lease_ID from Sheet 1.' },
        { topic: 'Rent-Free Holidays', guide: 'In Rent_Slabs, enter Rent_Amount_INR = 0 for any fit-out or mid-lease rent-free period.' },
        { topic: 'Advance_Adjusted_Periods', guide: 'If upfront advance rent will be adjusted against the final N months (so final N months have ₹0 cash outflow), enter N here.' },
        { topic: 'Batch Limit', guide: 'Up to 500 leases per upload. Delete the 3 sample rows and paste your own portfolio.' },
    ]);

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
        wb = XLSX.read(buf, { type: 'buffer', cellDates: true });
    } else if (csvText && csvText.trim().length > 0) {
        wb = XLSX.read(csvText, { type: 'string', cellDates: true });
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
            const toDate = parseExcelDateValue(norm.todate || norm.enddate || norm.to);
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
        const endDate = parseExcelDateValue(norm.enddate || norm.todate || norm.expirydate);
        const termMonths = Math.round(parseCleanNumber(norm.leasetermmonths || norm.termmonths || norm.tenuremonths || norm.months, 0));

        if (!startDate) {
            warnings.push(`Row ${idx + 2} (${title}): Start_Date missing or invalid — defaulted to today.`);
        }

        const idKey = leaseId.toUpperCase();
        const linkedSlabs = slabsByLeaseId.get(idKey);
        if (linkedSlabs && linkedSlabs.length > 0) {
            linkedSlabs.sort((a, b) => a.fromDate.localeCompare(b.fromDate));
            matchedLeaseIds.add(idKey);
        }

        const baseRent = parseCleanNumber(
            norm.baserentinr ?? norm.monthlypayment ?? norm.rent ?? norm.periodicpayment ?? norm.baserent,
            linkedSlabs && linkedSlabs.length > 0 ? linkedSlabs[0].amount : 0
        );

        leases.push({
            leaseId,
            contractReference: leaseId,
            title,
            vendor: String(norm.vendor || norm.lessor || norm.landlord || '').trim(),
            scope: normalizeScope(norm.assetscope || norm.scope || norm.assetclass),
            commencementDate: startDate || new Date().toISOString().split('T')[0],
            ...(endDate ? { endDate } : {}),
            ...(termMonths > 0 ? { leaseTermMonths: termMonths } : {}),
            paymentFrequency: normalizeFrequency(norm.paymentfrequency || norm.frequency),
            paymentTiming: normalizeTiming(norm.paymenttiming || norm.timing),
            ibrType: String(norm.ibrtype || 'ANNUALISED').trim().toUpperCase() === 'PERIOD_SPECIFIC'
                ? 'PERIOD_SPECIFIC'
                : 'ANNUALISED',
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
            rentFreePeriods: Math.max(0, Math.round(parseCleanNumber(norm.rentfreeperiods ?? norm.rentfree, 0))),
            securityDeposit: parseCleanNumber(norm.securitydepositinr ?? norm.securitydeposit, 0),
            advanceAdjustedPeriods: Math.max(
                0,
                Math.round(parseCleanNumber(norm.advanceadjustedperiods ?? norm.advanceadjusted, 0))
            ),
            initialDirectCosts: parseCleanNumber(norm.initialdirectcostsinr ?? norm.initialdirectcosts, 0),
            leaseIncentives: parseCleanNumber(norm.leaseincentivesinr ?? norm.leaseincentives, 0),
            restorationCosts: parseCleanNumber(norm.restorationcostinr ?? norm.restorationcosts, 0),
            nonLeaseComponent: parseCleanNumber(norm.nonleasecaminr ?? norm.nonleasecomponent ?? norm.cam, 0),
            nonRecoverableGstRate: parseCleanNumber(norm.blockedgstpct ?? norm.nonrecoverablegstrate, 0),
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
