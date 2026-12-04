# Phase 121 — Neon Fresh Database Setup (Gujarati)

## આ પેકેજ શું કરે છે
આ repository ની હાલની migrations 001–003 અને હાલની seed file માટે fresh Neon database setup આપે છે. આ Phase 120 ની બીજી codebase માટે બનેલી 23-migration kit નથી.

## હાલના repository માં ચકાસેલી ફાઇલો
- `database/migrations/001_initial_schema.sql`
- `database/migrations/002_tenant_rls.sql`
- `database/migrations/003_society_invitations.sql`
- `database/seeds/001_demo_society.sql`

આ branch માં Demo Society seed ને સુધારી Surat, Gujarat સાથે A Wing અને B Wing તથા synthetic sample units બનાવવામાં આવે છે. કોઈ વાસ્તવિક રહેવાસીનું નામ, ફોન અથવા ચુકવણી વિગતો ઉમેરાતી નથી.

## સુરક્ષા મર્યાદા
- આ setup ફક્ત નવી અને સંપૂર્ણ ખાલી database માટે છે.
- કોઈ user tables, views અથવા sequences મળે તો preflight અટકી જાય છે.
- Existing અથવા production data ધરાવતી database પર આ script ચલાવશો નહીં.
- Migration 001 ફરીથી ચલાવવાની રીત તરીકે આ script નો ઉપયોગ ન કરવો.
- Setup વચ્ચે નિષ્ફળતા થાય તો એ જ database પર ફરીથી script ચલાવશો નહીં. પહેલાં database સ્થિતિનું નિષ્ણાત review કરાવો; fresh database બનાવવી વધુ સલામત હોઈ શકે.
- `DATABASE_URL` secret છે. તેને GitHub, screenshot, chat અથવા source file માં મૂકશો નહીં.

## જરૂરી સાધનો
- Bash
- PostgreSQL client `psql`
- Neon PostgreSQL connection string જેમાં `sslmode=require` અથવા `sslmode=verify-full` હોય

## ચલાવવાની રીત
Repository root માં:
1. Neon માં નવું database બનાવો. ખાતરી કરો કે તે ખાલી છે.
2. Terminal માં `DATABASE_URL` environment variable તરીકે સેટ કરો; command history અથવા screenshot માં secret દેખાય નહીં તેની કાળજી રાખો.
3. પહેલાં ફક્ત preflight ચલાવો: `bash scripts/neon-preflight.sh`
4. Preflight PASS થાય અને database ખરેખર નવી/ખાલી હોય ત્યાર પછી જ ચલાવો: `CONFIRM_EMPTY_NEON_DB=YES bash scripts/setup-neon-demo-society.sh`

## શું verify થાય છે
- જરૂરી core tables હાજર છે.
- Demo Society seed એક જ વાર હાજર છે અને Surat/Gujarat તરીકે ઓળખાય છે.
- Demo Society માં A Wing અને B Wing બંને હાજર છે.
- migration 002 દ્વારા સૂચવાયેલી 19 tenant tables પર RLS અને FORCE RLS ચાલુ છે.

## શું આથી હજી સાબિત થતું નથી
- NestJS build/Jest tests
- Firebase authentication અથવા Flutter integration
- API database role permissions અને production RLS behavior
- Backup/restore drill
- Live application deployment/smoke test
- Existing database માટે upgrade/migration path

આ checks અલગથી કરવાની રહેશે. Live Neon પર કોઈ migration આ દસ્તાવેજ લખવાથી આપમેળે ચલાતી નથી.


## GitHub Actions દ્વારા manual deploy

Repository માં `.github/workflows/neon-fresh-db-deploy.yml` workflow ઉમેરાયેલ છે. આ workflow આપમેળે deploy કરતું નથી; માત્ર GitHub Actions માંથી manual trigger થાય છે.

1. GitHub Repository → Settings → Environments માં `neon-production` environment બનાવો.
2. તે environment માં `NEON_DATABASE_URL` નામનું secret ઉમેરો. Secret માં Neon PostgreSQL URL અને `sslmode=require` હોવું જોઈએ.
3. GitHub → Actions → Neon Fresh Database Deploy → Run workflow ખોલો.
4. ફક્ત ખાતરી હોય કે પસંદ કરેલી Neon database નવી અને ખાલી છે ત્યારે જ `confirm_empty_database` ને true કરો.
5. Workflow preflight પછી migrations 001–003, synthetic demo seed અને post-deploy checks ચલાવે છે.

જો environment/secret configure ન હોય તો workflow સ્પષ્ટ error સાથે અટકશે. આ workflow કોઈ populated database માટે નથી. Existing data હોય તો આ manual deploy ચલાવશો નહીં.
