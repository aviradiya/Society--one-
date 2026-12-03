# Society One — Local Setup (Gujarati)

આ દસ્તાવેજ developer અથવા technical support માટે છે. હજી production deployment માટે નથી.

## જરૂરી વસ્તુઓ
- Node.js 20+
- Docker Desktop અથવા PostgreSQL 16
- Firebase project (Phone Authentication ચાલુ કરેલું હોય)

## API શરૂ કરવું
1. `apps/api` ફોલ્ડરમાં `.env.example` ની નકલ `.env` તરીકે બનાવો.
2. Local development માટે જ `DATABASE_URL` સેટ કરો.
3. Repository root પર `docker compose up -d postgres` ચલાવો.
4. `apps/api` માં `npm install`, પછી `npm run build` અને `npm test` ચલાવો.
5. API ચલાવવા `npm run start:dev` ચલાવો.
6. Health check: `GET http://localhost:3000/api/v1/health`.

## Database schema
`database/migrations/001_initial_schema.sql` ફક્ત નવી ખાલી development database પર ચલાવવી. હાલ automated migration runner ઉમેરાયેલો નથી. Production અથવા કોઈ existing database પર ચલાવશો નહીં.

## સુરક્ષા
- `.env`, Firebase service-account JSON અથવા secrets GitHub પર ક્યારેય commit ન કરશો.
- Demoમાં ફક્ત synthetic names અને phone numbers વાપરો.
- આ starter હજી production-ready નથી; tenant authorization અને RLS ચકાસ્યા વગર live society data ઉમેરશો નહીં.
