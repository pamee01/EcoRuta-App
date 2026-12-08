/// Esquema + datos iniciales. Es idempotente: se puede ejecutar en cada arranque.
const schemaSql = r'''
CREATE TABLE IF NOT EXISTS zones (
  id        TEXT PRIMARY KEY,
  name      TEXT NOT NULL,
  schedule  TEXT NOT NULL,
  path_json TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id            TEXT PRIMARY KEY,
  cedula        TEXT NOT NULL UNIQUE,
  name          TEXT NOT NULL,
  email         TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role          TEXT NOT NULL CHECK (role IN ('citizen','driver','admin')),
  zone_id       TEXT REFERENCES zones(id),
  eco_points    INTEGER NOT NULL DEFAULT 0 CHECK (eco_points >= 0),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Bases creadas antes de que existiera el rol admin.
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ('citizen','driver','admin'));
CREATE UNIQUE INDEX IF NOT EXISTS users_email_lower ON users (lower(email));

CREATE TABLE IF NOT EXISTS reports (
  id          TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL REFERENCES users(id),
  zone_id     TEXT REFERENCES zones(id),
  description TEXT NOT NULL,
  lat         DOUBLE PRECISION NOT NULL,
  lng         DOUBLE PRECISION NOT NULL,
  photo_url   TEXT,
  status      TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','collected')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE reports ADD COLUMN IF NOT EXISTS points_awarded BOOLEAN NOT NULL DEFAULT false;
UPDATE reports SET points_awarded = true WHERE status = 'collected' AND NOT points_awarded;
-- Reportes antiguos sin zona: toman la de su autor en cuanto la tenga.
UPDATE reports r SET zone_id = u.zone_id FROM users u
  WHERE u.id = r.user_id AND r.zone_id IS NULL AND u.zone_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS reports_user_idx ON reports (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS reports_zone_idx ON reports (zone_id, status);

CREATE TABLE IF NOT EXISTS messages (
  id          BIGSERIAL PRIMARY KEY,
  zone_id     TEXT NOT NULL REFERENCES zones(id),
  sender_id   TEXT NOT NULL REFERENCES users(id),
  sender_name TEXT NOT NULL,
  text        TEXT NOT NULL,
  at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS messages_zone_idx ON messages (zone_id, at DESC);

CREATE TABLE IF NOT EXISTS rewards (
  id   TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  cost INTEGER NOT NULL CHECK (cost > 0)
);

CREATE TABLE IF NOT EXISTS redemptions (
  id         TEXT PRIMARY KEY,
  user_id    TEXT NOT NULL REFERENCES users(id),
  reward_id  TEXT NOT NULL REFERENCES rewards(id),
  cost       INTEGER NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS redemptions_user_idx ON redemptions (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS device_tokens (
  token      TEXT PRIMARY KEY,
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform   TEXT NOT NULL DEFAULT 'android',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS device_tokens_user_idx ON device_tokens (user_id);

INSERT INTO zones (id, name, schedule, path_json) VALUES
 ('z1','Zona Centro','Lunes, miércoles y viernes · 7:00 AM',
  '[[18.4617,-69.3086],[18.4630,-69.3050],[18.4660,-69.3020],[18.4690,-69.3000]]'),
 ('z2','Zona Villa Providencia','Martes y jueves · 8:00 AM',
  '[[18.4500,-69.3200],[18.4540,-69.3150],[18.4580,-69.3110]]')
ON CONFLICT (id) DO NOTHING;

INSERT INTO rewards (id, name, cost) VALUES
 ('r1','Bolsa reutilizable',50),
 ('r2','Descuento 10% en colmado aliado',100),
 ('r3','Kit de reciclaje',200)
ON CONFLICT (id) DO NOTHING;
''';
