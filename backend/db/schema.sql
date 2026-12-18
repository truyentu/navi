-- navi2 Backend Relational Schema (M09 / M1-B3, SQLite/PostgreSQL-portable)
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS device_trials (
    device_id        TEXT PRIMARY KEY CHECK (length(device_id) BETWEEN 8 AND 128),
    account_id       TEXT CHECK (account_id IS NULL OR length(account_id) BETWEEN 1 AND 128),
    platform         TEXT NOT NULL CHECK (platform IN ('ios', 'android_gms', 'android_direct', 'android_appgallery')),
    started_at       TEXT NOT NULL,
    trial_expires_at TEXT NOT NULL,
    created_at       TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_device_trials_account ON device_trials(account_id);

CREATE TABLE IF NOT EXISTS auth_sessions (
    session_id         TEXT PRIMARY KEY,
    device_id          TEXT NOT NULL REFERENCES device_trials(device_id) ON DELETE CASCADE,
    account_id         TEXT,
    access_token_hash  TEXT NOT NULL UNIQUE CHECK (length(access_token_hash) = 64),
    refresh_token_hash TEXT NOT NULL UNIQUE CHECK (length(refresh_token_hash) = 64),
    access_expires_at  TEXT NOT NULL,
    refresh_expires_at TEXT NOT NULL,
    revoked_at         TEXT,
    created_at         TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_auth_sessions_device ON auth_sessions(device_id);

CREATE TABLE IF NOT EXISTS entitlements (
    subject_key  TEXT PRIMARY KEY,
    account_id   TEXT,
    device_id    TEXT,
    tier         TEXT NOT NULL CHECK (tier IN ('free', 'trial', 'pro')),
    active_until TEXT,
    updated_at   TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_entitlements_account ON entitlements(account_id);

CREATE TABLE IF NOT EXISTS community_pins (
    pin_id          TEXT PRIMARY KEY,
    device_id       TEXT NOT NULL,
    account_id      TEXT,
    lat             REAL NOT NULL CHECK (lat BETWEEN -90.0 AND 90.0),
    lon             REAL NOT NULL CHECK (lon BETWEEN -180.0 AND 180.0),
    cam_type        INTEGER NOT NULL CHECK (cam_type BETWEEN 1 AND 4),
    zone_flag_bit   INTEGER CHECK (zone_flag_bit IS NULL OR zone_flag_bit BETWEEN 0 AND 5),
    speed_limit_kph INTEGER CHECK (speed_limit_kph IS NULL OR speed_limit_kph BETWEEN 10 AND 120),
    heading_deg     INTEGER CHECK (heading_deg IS NULL OR heading_deg BETWEEN 0 AND 359),
    status          TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'approved', 'rejected')),
    created_at      TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_community_pins_status ON community_pins(status);

CREATE TABLE IF NOT EXISTS offline_packs (
    pack_id       TEXT PRIMARY KEY,
    release_id    TEXT NOT NULL,
    province_code TEXT NOT NULL UNIQUE,
    size_bytes    INTEGER NOT NULL CHECK (size_bytes >= 1),
    sha256        TEXT NOT NULL CHECK (length(sha256) = 64),
    r2_url        TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS speedcam_deltas (
    version      TEXT PRIMARY KEY,
    payload_json TEXT NOT NULL,
    sha256       TEXT NOT NULL CHECK (length(sha256) = 64),
    created_at   TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS device_overrides (
    model_id      TEXT NOT NULL CHECK (length(model_id) BETWEEN 1 AND 64),
    fw_ver        TEXT NOT NULL CHECK (length(fw_ver) BETWEEN 1 AND 64),
    version       TEXT NOT NULL,
    override_json TEXT NOT NULL,
    updated_at    TEXT NOT NULL,
    PRIMARY KEY (model_id, fw_ver)
);
