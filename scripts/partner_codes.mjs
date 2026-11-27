#!/usr/bin/env node
// Codes partenaires WakeApp (lycées, mairies, associations).
//
//   node scripts/partner_codes.mjs create --name "Lycée Voltaire" --seats 450
//   node scripts/partner_codes.mjs create --name "Lycée Voltaire" --single 120
//   node scripts/partner_codes.mjs list
//   node scripts/partner_codes.mjs seats lycee-voltaire-k3f9q 600
//   node scripts/partner_codes.mjs disable lycee-voltaire-k3f9q
//
// create : un code commun (--seats places) ou N codes individuels (--single N,
// une place chacun). Accès God jusqu'au --until inclus (défaut 2027-08-31, heure
// de Paris). Écrit le lien et le QR code dans _HUB/partenaires/<code>/, ou un CSV
// des codes individuels. Agit sur la base de production (projet CEO OS).
//
// Le schéma et les règles sont dans supabase/migrations/20261119_partner_codes.sql.

import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { randomInt } from "node:crypto";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const QRCode = require("qrcode");

const PROJECT_REF = "fyjojdynapdaoinpooyd";
const ACCESS_URL = "https://the-wakeapp.com/acces/?c=";
const DEFAULT_UNTIL = "2027-08-31";
const KINDS = new Set(["lycee", "mairie", "association", "autre"]);
// No 0/o, 1/l/i: a code read aloud or copied by hand stays unambiguous.
const ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789";

const repoRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const outRoot = join(repoRoot, "_HUB", "partenaires");

function sql(query) {
  const raw = execFileSync(
    "supabase",
    ["db", "query", "--linked", "--project-ref", PROJECT_REF, "-o", "json", query],
    { cwd: repoRoot, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  const start = raw.indexOf("{");
  if (start < 0) throw new Error(`Réponse inattendue de Supabase :\n${raw}`);
  const parsed = JSON.parse(raw.slice(start));
  if (parsed.error) throw new Error(JSON.stringify(parsed.error));
  return parsed.rows ?? [];
}

const lit = (value) => `'${String(value).replace(/'/g, "''")}'`;

function slugOf(name) {
  return name
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 30)
    .replace(/-+$/g, "");
}

function suffix(length) {
  let out = "";
  for (let i = 0; i < length; i++) out += ALPHABET[randomInt(ALPHABET.length)];
  return out;
}

function parseArgs(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token.startsWith("--")) {
      const key = token.slice(2);
      const next = argv[i + 1];
      if (next === undefined || next.startsWith("--")) args[key] = true;
      else {
        args[key] = next;
        i++;
      }
    } else args._.push(token);
  }
  return args;
}

function positiveInt(value, flag) {
  const n = Number(value);
  if (!Number.isInteger(n) || n <= 0) throw new Error(`${flag} doit être un entier positif.`);
  return n;
}

function endsAtSql(until) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(until)) throw new Error("--until attend une date AAAA-MM-JJ.");
  // The last day is included: access ends at midnight, Paris time, the day after.
  return `((date ${lit(until)} + 1)::timestamp at time zone 'Europe/Paris')`;
}

async function create(args) {
  const name = typeof args.name === "string" ? args.name.trim() : "";
  if (!name) throw new Error('--name "Nom du partenaire" est obligatoire.');
  const kind = typeof args.kind === "string" ? args.kind : "lycee";
  if (!KINDS.has(kind)) throw new Error(`--kind doit être l'un de : ${[...KINDS].join(", ")}.`);
  const until = typeof args.until === "string" ? args.until : DEFAULT_UNTIL;
  const slug = slugOf(name) || "partenaire";
  const note = typeof args.note === "string" ? args.note : null;

  if (args.single !== undefined) {
    const count = positiveInt(args.single, "--single");
    const codes = Array.from({ length: count }, () => `${slug}-${suffix(6)}`);
    const values = codes
      .map(
        (code) =>
          `(${lit(code)}, ${lit(name)}, ${lit(kind)}, ${endsAtSql(until)}, 1, ${note ? lit(note) : "null"})`,
      )
      .join(",\n");
    sql(`insert into public.partner_codes
           (code, partner_name, partner_kind, access_ends_at, max_redemptions, note)
         values ${values};`);
    const dir = join(outRoot, `${slug}-individuels-${new Date().toISOString().slice(0, 10)}`);
    mkdirSync(dir, { recursive: true });
    const csv = ["code,lien", ...codes.map((code) => `${code},${ACCESS_URL}${code}`)].join("\n");
    writeFileSync(join(dir, "codes.csv"), `${csv}\n`);
    console.log(`${count} codes individuels créés pour ${name}, jusqu'au ${until} inclus.`);
    console.log(`Liste : ${join(dir, "codes.csv")}`);
    return;
  }

  const seats = positiveInt(args.seats, "--seats");
  const code = `${slug}-${suffix(5)}`;
  sql(`insert into public.partner_codes
         (code, partner_name, partner_kind, access_ends_at, max_redemptions, note)
       values (${lit(code)}, ${lit(name)}, ${lit(kind)}, ${endsAtSql(until)}, ${seats}, ${note ? lit(note) : "null"});`);

  const url = `${ACCESS_URL}${code}`;
  const dir = join(outRoot, code);
  mkdirSync(dir, { recursive: true });
  const qr = { errorCorrectionLevel: "M", margin: 2, color: { dark: "#0A0A0B", light: "#FFFFFF" } };
  await QRCode.toFile(join(dir, "qr.png"), url, { ...qr, width: 1200 });
  writeFileSync(join(dir, "qr.svg"), await QRCode.toString(url, { ...qr, type: "svg" }));
  writeFileSync(
    join(dir, "lien.txt"),
    `${name}\n${url}\nCode : ${code}\n${seats} places, accès God jusqu'au ${until} inclus.\n`,
  );
  console.log(`Code créé : ${code}`);
  console.log(`Lien      : ${url}`);
  console.log(`Places    : ${seats}, accès God jusqu'au ${until} inclus`);
  console.log(`QR code   : ${join(dir, "qr.png")} (et qr.svg pour l'impression)`);
}

function list() {
  const rows = sql(`select c.code, c.partner_name, c.partner_kind, c.max_redemptions, c.active,
                           to_char(c.access_ends_at at time zone 'Europe/Paris' - interval '1 second', 'YYYY-MM-DD') as until,
                           count(r.id) as used
                    from public.partner_codes c
                    left join public.partner_redemptions r on r.code_id = c.id
                    group by c.id
                    order by c.created_at;`);
  if (rows.length === 0) {
    console.log("Aucun code partenaire.");
    return;
  }
  for (const row of rows) {
    const state = row.active ? "" : "  [désactivé]";
    console.log(
      `${row.code.padEnd(36)} ${String(row.used).padStart(4)}/${String(row.max_redemptions).padEnd(5)} ` +
        `jusqu'au ${row.until}  ${row.partner_name} (${row.partner_kind})${state}`,
    );
  }
}

function setSeats(code, value) {
  if (!code) throw new Error("Donne le code dont il faut changer les places.");
  const seats = positiveInt(value, "Le nombre de places");
  const rows = sql(`update public.partner_codes set max_redemptions = ${seats}
                    where code = ${lit(code.toLowerCase())} returning code, max_redemptions;`);
  console.log(rows.length ? `${rows[0].code} : ${rows[0].max_redemptions} places.` : "Code introuvable.");
}

function disable(code) {
  if (!code) throw new Error("Donne le code à désactiver.");
  const rows = sql(`update public.partner_codes set active = false
                    where code = ${lit(code.toLowerCase())} returning code;`);
  console.log(rows.length ? `Désactivé : ${rows[0].code}. Les accès déjà activés restent valables.` : "Code introuvable.");
}

const args = parseArgs(process.argv.slice(2));
const [command, target] = args._;
try {
  if (command === "create") await create(args);
  else if (command === "list") list();
  else if (command === "seats") setSeats(target, args._[2]);
  else if (command === "disable") disable(target);
  else {
    console.log(`Usage :
  node scripts/partner_codes.mjs create --name "Lycée Voltaire" --seats 450 [--kind lycee] [--until 2027-08-31] [--note "…"]
  node scripts/partner_codes.mjs create --name "Lycée Voltaire" --single 120
  node scripts/partner_codes.mjs list
  node scripts/partner_codes.mjs seats <code> <places>
  node scripts/partner_codes.mjs disable <code>`);
    process.exitCode = command ? 1 : 0;
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
