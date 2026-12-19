import ExcelJS from 'exceljs';
import { BulkMigrationLeaseInput } from './transition';

const CLEAN_PAGE_SETUP: Partial<ExcelJS.PageSetup> = {
    orientation: 'landscape',
    fitToPage: true,
    fitToWidth: 1,
    fitToHeight: 0,
    paperSize: 9,
    horizontalDpi: 300,
    verticalDpi: 300,
};

export interface MigrationTemplateColumn {
    header: string;
    key: string;
    width: number;
    note: string;
}

export const MIGRATION_COLUMNS: MigrationTemplateColumn[] = [
    { header: 'Lease Title *', key: 'title', width: 28, note: 'Unique descriptive name (e.g. Mumbai HQ Floor 5)' },
    { header: 'Contract Ref', key: 'contractReference', width: 16, note: 'Optional contract / agreement code' },
    { header: 'Vendor / Lessor', key: 'vendor', width: 22, note: 'Landlord / equipment lessor name' },
    { header: 'Asset Class', key: 'scope', width: 14, note: 'PROPERTY, EQUIPMENT, VEHICLE, IT, or LAND' },
    { header: 'Currency', key: 'currency', width: 10, note: 'INR, USD, EUR, or GBP (default INR)' },
    { header: 'Original Start Date', key: 'originalStartDate', width: 18, note: 'YYYY-MM-DD (helps auto-compute depreciated ROU if Audited ROU is blank)' },
    { header: 'Original Term (Months)', key: 'originalTermMonths', width: 20, note: 'Optional total original term in months (e.g. 60)' },
    { header: 'Remaining Months *', key: 'remainingTermMonths', width: 18, note: 'Remaining lease months from cutover date' },
    { header: 'Periodic Rent *', key: 'periodicPayment', width: 16, note: 'Current base rent per payment period' },
    { header: 'Frequency', key: 'paymentFrequency', width: 14, note: 'MONTHLY, QUARTERLY, SEMI_ANNUAL, or ANNUAL' },
    { header: 'Timing', key: 'paymentTiming', width: 12, note: 'END (Arrears) or BEGINNING (Advance)' },
    { header: 'Historical IBR (%) *', key: 'historicalIBR', width: 18, note: 'Incremental Borrowing Rate % p.a. (e.g. 9.25)' },
    { header: 'Escalation (% p.a.)', key: 'escalationRate', width: 18, note: 'Fixed contractual rent escalation % (0 if none)' },
    { header: 'Escalation Freq (Months)', key: 'escalationFrequencyMonths', width: 22, note: 'Months between escalations (default 12)' },
    { header: 'Rent-Free Periods', key: 'rentFreePeriods', width: 16, note: 'Remaining rent-free periods from cutover (default 0)' },
    { header: 'Security Deposit', key: 'securityDeposit', width: 16, note: 'Remaining refundable security deposit (optional)' },
    { header: 'Restoration / ARO Cost', key: 'restorationCosts', width: 20, note: 'Expected end-of-term dismantling/restoration cost (optional)' },
    { header: 'Audited Opening Liability (Optional)', key: 'carryingLiability', width: 30, note: 'LEAVE BLANK if unknown — engine computes PV & reconciles to Balance Sheet Total!' },
    { header: 'Audited Opening ROU (Optional)', key: 'carryingRou', width: 28, note: 'LEAVE BLANK if unknown — engine computes Retrospective ROU & reconciles to Balance Sheet Total!' },
];

/**
 * Generates an Excel-repair-free .xlsx migration template with realistic sample rows
 * demonstrating both known per-lease balances AND blank auto-reconciled rows.
 */
export async function generateMigrationTemplateExcel(): Promise<Buffer> {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools Ind AS 116 Platform';
    workbook.created = new Date();

    const ws = workbook.addWorksheet('Migration_Portfolio', {
        views: [{ state: 'frozen', ySplit: 1 }],
        pageSetup: CLEAN_PAGE_SETUP,
    });

    ws.columns = MIGRATION_COLUMNS.map((c) => ({
        header: c.header,
        key: c.key,
        width: c.width,
    }));

    const headerRow = ws.getRow(1);
    headerRow.height = 28;
    headerRow.eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 10.5 };
        cell.fill = {
            type: 'pattern',
            pattern: 'solid',
            fgColor: { argb: 'FF1E293B' },
        };
        cell.alignment = { vertical: 'middle', horizontal: 'center', wrapText: true };
        cell.border = {
            top: { style: 'thin', color: { argb: 'FFCBD5E1' } },
            bottom: { style: 'thin', color: { argb: 'FFCBD5E1' } },
            left: { style: 'thin', color: { argb: 'FFCBD5E1' } },
            right: { style: 'thin', color: { argb: 'FFCBD5E1' } },
        };
    });

    const sampleRows = [
        {
            title: 'Mumbai BKC Corporate HQ',
            contractReference: 'LSE-MUM-001',
            vendor: 'Maker Maxity Realty LLP',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2024-04-01',
            originalTermMonths: 60,
            remainingTermMonths: 36,
            periodicPayment: 450000,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
            historicalIBR: 9.25,
            escalationRate: 5,
            escalationFrequencyMonths: 12,
            rentFreePeriods: 0,
            securityDeposit: 2700000,
            restorationCosts: 500000,
            carryingLiability: 14850000,
            carryingRou: 13620000,
        },
        {
            title: 'Bengaluru Tech Park Floor 4',
            contractReference: 'LSE-BLR-002',
            vendor: 'Prestige Estates Projects',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2025-04-01',
            originalTermMonths: 60,
            remainingTermMonths: 48,
            periodicPayment: 280000,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'END',
            historicalIBR: 9.5,
            escalationRate: 5,
            escalationFrequencyMonths: 12,
            rentFreePeriods: 0,
            securityDeposit: 1680000,
            restorationCosts: 250000,
            carryingLiability: '',
            carryingRou: '',
        },
        {
            title: 'Pune Chakan Logistics Hub',
            contractReference: 'LSE-PUN-003',
            vendor: 'IndoSpace Industrial Parks',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2024-10-01',
            originalTermMonths: 48,
            remainingTermMonths: 30,
            periodicPayment: 540000,
            paymentFrequency: 'QUARTERLY',
            paymentTiming: 'END',
            historicalIBR: 9.0,
            escalationRate: 4,
            escalationFrequencyMonths: 12,
            rentFreePeriods: 0,
            securityDeposit: 1000000,
            restorationCosts: 0,
            carryingLiability: '',
            carryingRou: '',
        },
    ];

    sampleRows.forEach((row) => {
        const added = ws.addRow(row);
        added.eachCell({ includeEmpty: true }, (cell, colIdx) => {
            cell.font = { size: 10, color: { argb: 'FF0F172A' } };
            cell.border = {
                top: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                bottom: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                left: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                right: { style: 'thin', color: { argb: 'FFE2E8F0' } },
            };
            if (colIdx >= 18) {
                cell.fill = {
                    type: 'pattern',
                    pattern: 'solid',
                    fgColor: { argb: 'FFF0F9FF' },
                };
            }
        });
    });

    // Sheet 2: Instructions
    const guide = workbook.addWorksheet('Instructions_Guide', {
        pageSetup: CLEAN_PAGE_SETUP,
    });
    guide.columns = [
        { header: 'Column Name', key: 'header', width: 34 },
        { header: 'Guidance & Auto-Calculation Rules', key: 'note', width: 80 },
    ];
    const gHeader = guide.getRow(1);
    gHeader.height = 24;
    gHeader.eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 10.5 };
        cell.fill = {
            type: 'pattern',
            pattern: 'solid',
            fgColor: { argb: 'FF4F46E5' },
        };
    });
    MIGRATION_COLUMNS.forEach((c) => guide.addRow({ header: c.header, note: c.note }));
    guide.addRow({
        header: 'DON\'T KNOW PER-LEASE BALANCES?',
        note: 'Leave the last 2 columns BLANK for any or all leases! Enter your Balance Sheet Total Audited Lease Liability & Total Audited ROU in Fintools, and the engine computes every lease internally and allocates any variance pro-rata so your portfolio matches your Audited Balance Sheet to ₹0.00.',
    });

    const raw = await workbook.xlsx.writeBuffer();
    return Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
}

function normalizeHeader(h: string): string {
    return h
        .toLowerCase()
        .replace(/[*()%₹$]/g, '')
        .replace(/[^a-z0-9]+/g, '_')
        .replace(/^_+|_+$/g, '');
}

function toNum(v: unknown): number | null {
    if (v == null) return null;
    if (typeof v === 'number') return Number.isFinite(v) ? v : null;
    const cleaned = String(v).replace(/[₹$,%\s,]/g, '').trim();
    if (!cleaned) return null;
    const parsed = Number(cleaned);
    return Number.isFinite(parsed) ? parsed : null;
}

function toDateStr(v: unknown): string | undefined {
    if (v == null) return undefined;
    if (v instanceof Date && !Number.isNaN(v.getTime())) {
        return v.toISOString().split('T')[0];
    }
    const s = String(v).trim();
    if (!s) return undefined;
    if (/^\d{4}-\d{2}-\d{2}/.test(s)) return s.slice(0, 10);
    // Support DD/MM/YYYY or DD-MM-YYYY
    const dmy = s.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/);
    if (dmy) {
        return `${dmy[3]}-${dmy[2].padStart(2, '0')}-${dmy[1].padStart(2, '0')}`;
    }
    return undefined;
}

function parseCsvLine(line: string): string[] {
    const out: string[] = [];
    let cur = '';
    let inQuotes = false;
    for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (ch === '"') {
            if (inQuotes && line[i + 1] === '"') {
                cur += '"';
                i++;
            } else {
                inQuotes = !inQuotes;
            }
        } else if (ch === ',' && !inQuotes) {
            out.push(cur.trim());
            cur = '';
        } else {
            cur += ch;
        }
    }
    out.push(cur.trim());
    return out;
}

function mapRawRowToLease(row: Record<string, unknown>, rowIndex: number): BulkMigrationLeaseInput | null {
    const pick = (aliases: string[]): unknown => {
        for (const key of aliases) {
            if (row[key] !== undefined && row[key] !== null && String(row[key]).trim() !== '') {
                return row[key];
            }
        }
        return undefined;
    };

    const title = String(
        pick(['lease_title', 'title', 'lease_name', 'contract_name', 'asset_name', 'description']) ?? ''
    ).trim();
    const remainingTerm = toNum(
        pick(['remaining_months', 'remaining_term_months', 'remaining_term', 'term_months', 'term', 'months_left'])
    );
    const periodicPayment = toNum(
        pick(['periodic_rent', 'periodic_payment', 'monthly_rent', 'monthly_payment', 'rent', 'base_rent', 'payment'])
    );

    if (!title && remainingTerm == null && periodicPayment == null) {
        return null; // Blank row
    }

    const freqRaw = String(pick(['frequency', 'payment_frequency', 'billing_frequency']) ?? 'MONTHLY')
        .trim()
        .toUpperCase()
        .replace(/[\s-]+/g, '_');
    const validFreq = ['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'].includes(freqRaw)
        ? freqRaw
        : freqRaw.startsWith('Q')
            ? 'QUARTERLY'
            : freqRaw.startsWith('S')
                ? 'SEMI_ANNUAL'
                : freqRaw.startsWith('A') || freqRaw.startsWith('Y')
                    ? 'ANNUAL'
                    : 'MONTHLY';

    const timingRaw = String(pick(['timing', 'payment_timing', 'in_advance_arrears']) ?? 'END')
        .trim()
        .toUpperCase();
    const validTiming =
        timingRaw.includes('BEG') || timingRaw.includes('ADV')
            ? 'BEGINNING'
            : timingRaw.includes('MID')
                ? 'MID'
                : 'END';

    const scopeRaw = String(pick(['asset_class', 'scope', 'asset_type', 'category']) ?? 'PROPERTY')
        .trim()
        .toUpperCase();

    const carryingLiab = toNum(
        pick([
            'audited_opening_liability_optional',
            'audited_opening_liability',
            'carrying_liability',
            'opening_liability',
            'lease_liability',
            'closing_liability',
        ])
    );
    const carryingRou = toNum(
        pick([
            'audited_opening_rou_optional',
            'audited_opening_rou',
            'carrying_rou',
            'opening_rou',
            'rou_asset',
            'closing_rou',
        ])
    );

    return {
        title: title || `Migrated Lease #${rowIndex}`,
        contractReference: String(
            pick(['contract_ref', 'contract_reference', 'reference', 'ref', 'lease_id']) ?? ''
        ).trim(),
        vendor: String(pick(['vendor_lessor', 'vendor', 'lessor', 'landlord']) ?? '').trim(),
        scope: scopeRaw || 'PROPERTY',
        currency: String(pick(['currency', 'ccy']) ?? 'INR').trim().toUpperCase(),
        originalStartDate: toDateStr(
            pick(['original_start_date', 'commencement_date', 'start_date', 'lease_start'])
        ),
        originalTermMonths:
            toNum(pick(['original_term_months', 'original_term', 'total_term_months'])) ?? undefined,
        remainingTermMonths: Math.max(1, Math.round(remainingTerm ?? 36)),
        periodicPayment: Math.max(0, periodicPayment ?? 0),
        paymentFrequency: validFreq,
        paymentTiming: validTiming,
        historicalIBR: toNum(pick(['historical_ibr', 'ibr', 'discount_rate', 'discount_rate_pct'])) ?? 9.0,
        ibrType: 'ANNUALISED',
        escalationRate: toNum(pick(['escalation_p_a', 'escalation_rate', 'escalation', 'annual_escalation'])) ?? 0,
        escalationFrequencyMonths: Math.max(
            1,
            Math.round(toNum(pick(['escalation_freq_months', 'escalation_frequency_months', 'escalation_frequency'])) ?? 12)
        ),
        rentFreePeriods: Math.max(
            0,
            Math.round(toNum(pick(['rent_free_periods', 'rent_free_months', 'rent_free'])) ?? 0)
        ),
        securityDeposit: Math.max(0, toNum(pick(['security_deposit', 'deposit'])) ?? 0),
        restorationCosts: Math.max(
            0,
            toNum(pick(['restoration_aro_cost', 'restoration_costs', 'aro', 'restoration'])) ?? 0
        ),
        carryingLiability: carryingLiab != null && carryingLiab > 0 ? carryingLiab : null,
        carryingRou: carryingRou != null && carryingRou > 0 ? carryingRou : null,
    };
}

/**
 * Parses an uploaded .xlsx (base64) or .csv (text/base64) spreadsheet into BulkMigrationLeaseInput[].
 */
export async function parseMigrationSpreadsheet(
    fileName: string,
    fileBase64?: string,
    csvText?: string
): Promise<BulkMigrationLeaseInput[]> {
    const lower = (fileName || '').toLowerCase();
    const rawRows: Record<string, unknown>[] = [];

    if (lower.endsWith('.xlsx') && fileBase64) {
        const workbook = new ExcelJS.Workbook();
        const buf = Buffer.from(fileBase64, 'base64');
        await workbook.xlsx.load(buf as any);
        const ws = workbook.worksheets[0];
        if (!ws) throw new Error('Uploaded Excel workbook has no worksheets.');

        const headers: string[] = [];
        ws.getRow(1).eachCell({ includeEmpty: true }, (cell, colNumber) => {
            const val = cell.text || String(cell.value ?? '');
            headers[colNumber - 1] = normalizeHeader(val);
        });

        ws.eachRow((row, rowNumber) => {
            if (rowNumber === 1) return;
            const obj: Record<string, unknown> = {};
            row.eachCell({ includeEmpty: true }, (cell, colNumber) => {
                const key = headers[colNumber - 1];
                if (!key) return;
                const val = cell.value;
                if (val && typeof val === 'object' && 'result' in (val as any)) {
                    obj[key] = (val as any).result;
                } else if (val && typeof val === 'object' && 'text' in (val as any)) {
                    obj[key] = (val as any).text;
                } else {
                    obj[key] = val;
                }
            });
            rawRows.push(obj);
        });
    } else {
        const text = csvText || (fileBase64 ? Buffer.from(fileBase64, 'base64').toString('utf8') : '');
        const lines = text
            .replace(/^\uFEFF/, '')
            .split(/\r?\n/)
            .map((l) => l.trim())
            .filter((l) => l.length > 0);
        if (lines.length < 2) {
            throw new Error('CSV must include a header row and at least one lease row.');
        }
        const headers = parseCsvLine(lines[0]).map(normalizeHeader);
        for (let i = 1; i < lines.length; i++) {
            const cells = parseCsvLine(lines[i]);
            const obj: Record<string, unknown> = {};
            headers.forEach((h, idx) => {
                if (h) obj[h] = cells[idx] ?? '';
            });
            rawRows.push(obj);
        }
    }

    const parsed: BulkMigrationLeaseInput[] = [];
    rawRows.forEach((r, idx) => {
        const mapped = mapRawRowToLease(r, idx + 1);
        if (mapped) parsed.push(mapped);
    });

    if (parsed.length === 0) {
        throw new Error('No valid lease rows found in the uploaded file.');
    }
    return parsed;
}
