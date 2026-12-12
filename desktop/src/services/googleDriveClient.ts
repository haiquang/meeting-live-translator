import { AppSettings } from '../models/settings';
import { PlatformBridge } from './platformBridge';

export type GoogleDriveMinutesFormat = 'docx' | 'pdf' | 'md';

export const DRIVE_MINUTES_MIME_TYPES: Record<GoogleDriveMinutesFormat, string> = {
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  pdf: 'application/pdf',
  md: 'text/markdown; charset=utf-8',
};

export interface GoogleDriveTokens {
  accessToken: string;
  refreshToken: string;
  expiresAtMs: number;
  connectedEmail?: string;
  grantedScope: string;
}

export interface GoogleDriveSyncFilePayload {
  fileName: string;
  mimeType: string;
  data: Uint8Array;
}

export interface GoogleDriveSyncResult {
  dayFolderID: string;
  dayFolderName: string;
  rootFolderName: string;
  dayFolderURL: string;
  uploadedFileNames: string[];
  syncedAtMs: number;
}

function pad2(n: number): string {
  return String(n).padStart(2, '0');
}

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function isTokenExpiredOrExpiringSoon(tokens: GoogleDriveTokens, nowMs = Date.now()): boolean {
  return nowMs + 60_000 >= tokens.expiresAtMs;
}

export function selectedGoogleDriveMinutesFormats(
  settings: Pick<AppSettings, 'googleDriveSyncDocx' | 'googleDriveSyncPdf' | 'googleDriveSyncMarkdown'>
): GoogleDriveMinutesFormat[] {
  const out: GoogleDriveMinutesFormat[] = [];
  if (settings.googleDriveSyncDocx) out.push('docx');
  if (settings.googleDriveSyncPdf) out.push('pdf');
  if (settings.googleDriveSyncMarkdown) out.push('md');
  return out.length > 0 ? out : ['docx'];
}

export interface ResolvedGoogleDriveOAuth {
  clientID: string;
  clientSecret: string;
  isCustom: boolean;
  useFullScope: boolean;
}

export const GoogleDriveOAuthConfig = {
  builtInCredentials(): { clientID: string; clientSecret: string } {
    const clientID = (import.meta.env.VITE_GOOGLE_DRIVE_CLIENT_ID ?? '').trim();
    const clientSecret = clientID ? (import.meta.env.VITE_GOOGLE_DRIVE_CLIENT_SECRET ?? '').trim() : '';
    return { clientID, clientSecret };
  },

  hasBuiltInCredentials(): boolean {
    return Boolean(this.builtInCredentials().clientID);
  },

  resolve(
    settings: Pick<
      AppSettings,
      'googleDriveClientID' | 'googleDriveClientSecret' | 'googleDriveUseFullScope'
    >,
    builtInOverride?: { clientID: string; clientSecret: string }
  ): ResolvedGoogleDriveOAuth {
    const customID = settings.googleDriveClientID.trim();
    if (customID) {
      return {
        clientID: customID,
        clientSecret: settings.googleDriveClientSecret.trim(),
        isCustom: true,
        useFullScope: settings.googleDriveUseFullScope,
      };
    }
    const builtIn = builtInOverride ?? this.builtInCredentials();
    return {
      clientID: builtIn.clientID.trim(),
      clientSecret: builtIn.clientSecret.trim(),
      isCustom: false,
      // Built-in verified app strictly uses drive.file to avoid restricted scope audit
      useFullScope: false,
    };
  },
};

export const GoogleDriveFileNaming = {
  dailyFolderName(dateMs: number): string {
    const d = new Date(dateMs);
    return `${d.getFullYear()}${pad2(d.getMonth() + 1)}${pad2(d.getDate())}`;
  },

  dateTimePrefix(dateMs: number): string {
    const d = new Date(dateMs);
    return `${d.getFullYear()}${pad2(d.getMonth() + 1)}${pad2(d.getDate())}_${pad2(d.getHours())}${pad2(d.getMinutes())}`;
  },

  extractFolderID(rawInput: string): string | null {
    const trimmed = rawInput.trim();
    if (!trimmed) return null;

    const folderMatch = trimmed.match(/\/folders\/([A-Za-z0-9_-]{8,})/);
    if (folderMatch) return folderMatch[1];

    const idMatch = trimmed.match(/[?&]id=([A-Za-z0-9_-]{8,})/);
    if (idMatch) return idMatch[1];

    if (trimmed.includes('://') || trimmed.includes('/') || /\s/.test(trimmed)) {
      return null;
    }
    return /^[A-Za-z0-9_-]{8,}$/.test(trimmed) ? trimmed : null;
  },

  sanitizeFileComponent(raw: string, maxLength = 80): string {
    // Strip characters disallowed on Windows / macOS / Linux filenames and collapse whitespace
    const replaced = raw
      .replace(/[\u0000-\u001f\u007f/\\:*?"<>|\r\n\t]+/g, ' ')
      .replace(/\s+/g, ' ')
      .replace(/^[.\s]+|[.\s]+$/g, '');
    if (!replaced) return '';
    if (replaced.length <= maxLength) return replaced;
    return replaced.slice(0, maxLength).replace(/^[.\s]+|[.\s]+$/g, '');
  },

  resolveMeetingTitle(
    explicitTitle: string | undefined | null,
    minutesMarkdown: string,
    isVietnamese: boolean
  ): string {
    if (explicitTitle) {
      const sanitized = this.sanitizeFileComponent(explicitTitle);
      if (sanitized) return sanitized;
    }

    const fieldPrefixes = [
      '**chủ đề:**',
      '**chủ đề**:',
      'chủ đề:',
      '**subject:**',
      '**subject**:',
      'subject:',
      '**topic:**',
      '**topic**:',
      'topic:',
      '**tiêu đề:**',
      '**tiêu đề**:',
      'tiêu đề:',
      '**title:**',
      '**title**:',
      'title:',
    ];

    const genericHeadings = new Set([
      'biên bản cuộc họp',
      'minutes of meeting',
      'meeting minutes',
      'thông tin chung',
      'meeting metadata',
    ]);

    const lines = minutesMarkdown.split(/\r?\n/);
    for (const rawLine of lines) {
      let line = rawLine.trim();
      if (line.startsWith('- ') || line.startsWith('* ')) {
        line = line.slice(2).trim();
      }
      const lower = line.toLowerCase();
      for (const prefix of fieldPrefixes) {
        if (lower.startsWith(prefix)) {
          const val = line.slice(prefix.length).replace(/\*\*/g, '').trim();
          const sanitized = this.sanitizeFileComponent(val);
          if (sanitized) return sanitized;
        }
      }
    }

    for (const rawLine of lines) {
      const line = rawLine.trim();
      if (!line.startsWith('# ')) continue;
      let heading = line.slice(2).replace(/\*\*/g, '').trim();
      for (const genericPrefix of [
        'biên bản cuộc họp:',
        'biên bản cuộc họp -',
        'meeting minutes:',
        'meeting minutes -',
        'minutes of meeting:',
        'minutes of meeting -',
      ]) {
        if (heading.toLowerCase().startsWith(genericPrefix)) {
          heading = heading.slice(genericPrefix.length).trim();
        }
      }
      if (heading && !genericHeadings.has(heading.toLowerCase())) {
        const sanitized = this.sanitizeFileComponent(heading);
        if (sanitized) return sanitized;
      }
    }

    return isVietnamese ? 'Cuộc họp' : 'Meeting';
  },

  transcriptFileName(startedAtMs: number, title: string, isVietnamese: boolean): string {
    const prefix = this.dateTimePrefix(startedAtMs);
    const sanitized = this.sanitizeFileComponent(title) || (isVietnamese ? 'Cuộc họp' : 'Meeting');
    const suffix = isVietnamese ? 'Transcript & Dịch' : 'Transcript & Translation';
    return `${prefix} - ${sanitized} - ${suffix}.md`;
  },

  minutesFileName(
    startedAtMs: number,
    title: string,
    format: GoogleDriveMinutesFormat,
    isVietnamese: boolean
  ): string {
    const prefix = this.dateTimePrefix(startedAtMs);
    const sanitized = this.sanitizeFileComponent(title) || (isVietnamese ? 'Cuộc họp' : 'Meeting');
    const suffix = isVietnamese ? 'Biên bản' : 'Minutes';
    return `${prefix} - ${sanitized} - ${suffix}.${format}`;
  },

  escapeDriveQueryLiteral(value: string): string {
    return value.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
  },

  buildMultipartUploadBody(
    metadataJSON: string,
    mimeType: string,
    fileData: Uint8Array,
    boundary: string
  ): Uint8Array {
    const encoder = new TextEncoder();
    const part1 = encoder.encode(
      `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${metadataJSON}\r\n--${boundary}\r\nContent-Type: ${mimeType}\r\n\r\n`
    );
    const part3 = encoder.encode(`\r\n--${boundary}--\r\n`);
    const out = new Uint8Array(part1.length + fileData.length + part3.length);
    out.set(part1, 0);
    out.set(fileData, part1.length);
    out.set(part3, part1.length + fileData.length);
    return out;
  },
};

export async function generatePKCE(): Promise<{ codeVerifier: string; codeChallenge: string; state: string }> {
  const verifierBytes = new Uint8Array(32);
  crypto.getRandomValues(verifierBytes);
  const codeVerifier = base64UrlEncode(verifierBytes);

  const stateBytes = new Uint8Array(24);
  crypto.getRandomValues(stateBytes);
  const state = base64UrlEncode(stateBytes);

  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(codeVerifier));
  const codeChallenge = base64UrlEncode(new Uint8Array(digest));
  return { codeVerifier, codeChallenge, state };
}

export class GoogleDriveClient {
  private static readonly AUTH_ENDPOINT = 'https://accounts.google.com/o/oauth2/v2/auth';
  private static readonly TOKEN_ENDPOINT = 'https://oauth2.googleapis.com/token';
  private static readonly USERINFO_ENDPOINT = 'https://www.googleapis.com/oauth2/v2/userinfo';
  private static readonly DRIVE_FILES_BASE = 'https://www.googleapis.com/drive/v3/files';
  private static readonly DRIVE_UPLOAD_BASE = 'https://www.googleapis.com/upload/drive/v3/files';

  private dayFolderCache = new Map<string, string>();
  private cachedTokens: GoogleDriveTokens | null = null;

  async loadTokens(): Promise<GoogleDriveTokens | null> {
    const raw = await PlatformBridge.loadGoogleDriveTokens();
    if (!raw) {
      this.cachedTokens = null;
      return null;
    }
    try {
      const parsed = JSON.parse(raw) as GoogleDriveTokens;
      if (!parsed.accessToken) {
        this.cachedTokens = null;
        return null;
      }
      this.cachedTokens = parsed;
      return parsed;
    } catch {
      this.cachedTokens = null;
      return null;
    }
  }

  private async saveTokens(tokens: GoogleDriveTokens): Promise<void> {
    this.cachedTokens = tokens;
    await PlatformBridge.saveGoogleDriveTokens(JSON.stringify(tokens));
  }

  async disconnect(): Promise<void> {
    this.cachedTokens = null;
    this.dayFolderCache.clear();
    await PlatformBridge.deleteGoogleDriveTokens();
  }

  async signIn(
    clientID: string,
    clientSecret: string,
    useFullScope: boolean
  ): Promise<GoogleDriveTokens> {
    const trimmedID = clientID.trim();
    const trimmedSecret = clientSecret.trim();
    if (!trimmedID) {
      throw new Error('Vui lòng nhập Google OAuth Client ID trước khi kết nối.');
    }

    const port = await PlatformBridge.oauthPrepareLoopback();
    const redirectUri = `http://127.0.0.1:${port}/callback`;
    const { codeVerifier, codeChallenge, state } = await generatePKCE();
    const scope = useFullScope
      ? 'https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/userinfo.email'
      : 'https://www.googleapis.com/auth/drive.file https://www.googleapis.com/auth/userinfo.email';

    const authParams = new URLSearchParams({
      client_id: trimmedID,
      redirect_uri: redirectUri,
      response_type: 'code',
      scope,
      access_type: 'offline',
      prompt: 'consent',
      state,
      code_challenge: codeChallenge,
      code_challenge_method: 'S256',
    });
    const authUrl = `${GoogleDriveClient.AUTH_ENDPOINT}?${authParams.toString()}`;

    await PlatformBridge.openExternalURL(authUrl);
    const callback = await PlatformBridge.oauthWaitCallback(180);

    if (callback.error) {
      throw new Error(`Google từ chối cấp quyền: ${callback.errorDescription || callback.error}`);
    }
    if (callback.state !== state) {
      throw new Error('Xác thực OAuth không khớp tham số bảo mật (state mismatch).');
    }
    if (!callback.code) {
      throw new Error('Không nhận được mã xác thực từ Google.');
    }

    const form = new URLSearchParams({
      code: callback.code,
      client_id: trimmedID,
      redirect_uri: redirectUri,
      grant_type: 'authorization_code',
      code_verifier: codeVerifier,
    });
    if (trimmedSecret) {
      form.set('client_secret', trimmedSecret);
    }

    const tokenRes = await this.postTokenForm(form);
    const tokens: GoogleDriveTokens = {
      accessToken: tokenRes.access_token,
      refreshToken: tokenRes.refresh_token || '',
      expiresAtMs: Date.now() + (tokenRes.expires_in ?? 3600) * 1000,
      grantedScope: tokenRes.scope || scope,
    };

    try {
      const uiRes = await fetch(GoogleDriveClient.USERINFO_ENDPOINT, {
        headers: { Authorization: `Bearer ${tokens.accessToken}` },
      });
      if (uiRes.ok) {
        const uiJson = (await uiRes.json()) as { email?: string };
        tokens.connectedEmail = uiJson.email;
      }
    } catch {
      // Optional user email display
    }

    this.dayFolderCache.clear();
    await this.saveTokens(tokens);
    return tokens;
  }

  async validAccessToken(clientID: string, clientSecret: string): Promise<string> {
    const existing = this.cachedTokens ?? (await this.loadTokens());
    if (!existing) {
      throw new Error('Chưa kết nối tài khoản Google Drive. Hãy vào Cài đặt để đăng nhập.');
    }
    if (!isTokenExpiredOrExpiringSoon(existing)) {
      return existing.accessToken;
    }

    const trimmedID = clientID.trim();
    const trimmedSecret = clientSecret.trim();
    if (!trimmedID) {
      throw new Error('Vui lòng nhập Google OAuth Client ID trong Cài đặt.');
    }
    if (!existing.refreshToken) {
      throw new Error('Phiên Google Drive đã hết hạn. Hãy ngắt kết nối và đăng nhập lại.');
    }

    const form = new URLSearchParams({
      client_id: trimmedID,
      refresh_token: existing.refreshToken,
      grant_type: 'refresh_token',
    });
    if (trimmedSecret) {
      form.set('client_secret', trimmedSecret);
    }

    const refreshed = await this.postTokenForm(form);
    const nextTokens: GoogleDriveTokens = {
      accessToken: refreshed.access_token,
      refreshToken: refreshed.refresh_token || existing.refreshToken,
      expiresAtMs: Date.now() + (refreshed.expires_in ?? 3600) * 1000,
      connectedEmail: existing.connectedEmail,
      grantedScope: refreshed.scope || existing.grantedScope,
    };
    await this.saveTokens(nextTokens);
    return nextTokens.accessToken;
  }

  async syncFiles(params: {
    clientID: string;
    clientSecret: string;
    rootFolderName: string;
    rootFolderIDInput: string;
    meetingDateMs: number;
    files: GoogleDriveSyncFilePayload[];
  }): Promise<GoogleDriveSyncResult> {
    const accessToken = await this.validAccessToken(params.clientID, params.clientSecret);
    const cleanRootName = params.rootFolderName.trim() || 'Summary';
    const explicitRootID = GoogleDriveFileNaming.extractFolderID(params.rootFolderIDInput);
    const dayName = GoogleDriveFileNaming.dailyFolderName(params.meetingDateMs);

    const uploadBatch = async (dayFolderID: string) => {
      const names: string[] = [];
      for (const f of params.files) {
        await this.upsertFile(f, dayFolderID, accessToken);
        names.push(f.fileName);
      }
      return names;
    };

    let dayFolderID = await this.ensureDailyFolder(
      cleanRootName,
      explicitRootID,
      dayName,
      accessToken
    );

    let uploadedFileNames: string[];
    try {
      uploadedFileNames = await uploadBatch(dayFolderID);
    } catch (err) {
      if (err instanceof DriveAPIError && err.statusCode === 404) {
        this.dayFolderCache.delete(`${explicitRootID ?? cleanRootName}::${dayName}`);
        dayFolderID = await this.ensureDailyFolder(
          cleanRootName,
          explicitRootID,
          dayName,
          accessToken
        );
        uploadedFileNames = await uploadBatch(dayFolderID);
      } else {
        throw err;
      }
    }

    return {
      dayFolderID,
      dayFolderName: dayName,
      rootFolderName: cleanRootName,
      dayFolderURL: `https://drive.google.com/drive/folders/${dayFolderID}`,
      uploadedFileNames,
      syncedAtMs: Date.now(),
    };
  }

  private async ensureDailyFolder(
    rootFolderName: string,
    explicitRootID: string | null,
    dayFolderName: string,
    accessToken: string
  ): Promise<string> {
    const cacheKey = `${explicitRootID ?? rootFolderName}::${dayFolderName}`;
    const cached = this.dayFolderCache.get(cacheKey);
    if (cached) return cached;

    const rootID =
      explicitRootID ?? (await this.findOrCreateFolder(rootFolderName, 'root', accessToken));
    const dayID = await this.findOrCreateFolder(dayFolderName, rootID, accessToken);
    this.dayFolderCache.set(cacheKey, dayID);
    return dayID;
  }

  private async findOrCreateFolder(
    name: string,
    parentID: string,
    accessToken: string
  ): Promise<string> {
    const existing = await this.findItemID(
      name,
      parentID,
      'application/vnd.google-apps.folder',
      accessToken
    );
    if (existing) return existing;

    const res = await this.fetchDriveJSON<{ id: string }>(
      `${GoogleDriveClient.DRIVE_FILES_BASE}?fields=id`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json; charset=UTF-8',
        },
        body: JSON.stringify({
          name,
          mimeType: 'application/vnd.google-apps.folder',
          parents: [parentID],
        }),
      }
    );
    return res.id;
  }

  private async findItemID(
    name: string,
    parentID: string,
    mimeType: string | null,
    accessToken: string
  ): Promise<string | null> {
    const escName = GoogleDriveFileNaming.escapeDriveQueryLiteral(name);
    const escParent = GoogleDriveFileNaming.escapeDriveQueryLiteral(parentID);
    let q = `name = '${escName}' and '${escParent}' in parents and trashed = false`;
    if (mimeType) {
      q += ` and mimeType = '${mimeType}'`;
    } else {
      q += ` and mimeType != 'application/vnd.google-apps.folder'`;
    }

    const qs = new URLSearchParams({
      q,
      fields: 'files(id,name)',
      pageSize: '1',
      spaces: 'drive',
    });
    const list = await this.fetchDriveJSON<{ files?: Array<{ id: string; name: string }> }>(
      `${GoogleDriveClient.DRIVE_FILES_BASE}?${qs.toString()}`,
      {
        headers: { Authorization: `Bearer ${accessToken}` },
      }
    );
    return list.files?.[0]?.id ?? null;
  }

  private async upsertFile(
    payload: GoogleDriveSyncFilePayload,
    folderID: string,
    accessToken: string
  ): Promise<void> {
    const existingID = await this.findItemID(payload.fileName, folderID, null, accessToken);
    if (existingID) {
      await this.fetchDriveJSON(
        `${GoogleDriveClient.DRIVE_UPLOAD_BASE}/${existingID}?uploadType=media`,
        {
          method: 'PATCH',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': payload.mimeType,
          },
          body: payload.data.buffer.slice(
            payload.data.byteOffset,
            payload.data.byteOffset + payload.data.byteLength
          ) as ArrayBuffer,
        }
      );
      return;
    }

    const boundary = `mlt_drive_${Math.random().toString(36).slice(2)}_${Date.now()}`;
    const metadataJSON = JSON.stringify({
      name: payload.fileName,
      parents: [folderID],
    });
    const body = GoogleDriveFileNaming.buildMultipartUploadBody(
      metadataJSON,
      payload.mimeType,
      payload.data,
      boundary
    );
    await this.fetchDriveJSON(`${GoogleDriveClient.DRIVE_UPLOAD_BASE}?uploadType=multipart&fields=id`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': `multipart/related; boundary=${boundary}`,
      },
      body: body.buffer.slice(body.byteOffset, body.byteOffset + body.byteLength) as ArrayBuffer,
    });
  }

  private async postTokenForm(form: URLSearchParams): Promise<{
    access_token: string;
    expires_in?: number;
    refresh_token?: string;
    scope?: string;
  }> {
    return await this.fetchDriveJSON(GoogleDriveClient.TOKEN_ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8' },
      body: form.toString(),
    });
  }

  private async fetchDriveJSON<T>(url: string, init: RequestInit): Promise<T> {
    const res = await fetch(url, init);
    const raw = await res.text();
    if (!res.ok) {
      let msg = raw.slice(0, 220) || `HTTP ${res.status}`;
      try {
        const obj = JSON.parse(raw) as {
          error_description?: string;
          error?: string | { message?: string };
        };
        if (obj.error_description) msg = obj.error_description;
        else if (typeof obj.error === 'object' && obj.error?.message) msg = obj.error.message;
        else if (typeof obj.error === 'string') msg = obj.error;
      } catch {
        // ignore JSON error parse fallback
      }
      throw new DriveAPIError(res.status, msg);
    }
    if (!raw.trim()) return {} as T;
    return JSON.parse(raw) as T;
  }
}

class DriveAPIError extends Error {
  constructor(
    public readonly statusCode: number,
    message: string
  ) {
    super(`Google Drive API (${statusCode}): ${message}`);
  }
}
