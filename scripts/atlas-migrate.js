#!/usr/bin/env node
/**
 * Migra o banco do Atlas M0 antigo para o novo (mesma DB, coleções + índices).
 * Uso:
 *   ATLAS_URI_OLD='...' ATLAS_URI_NEW='...' [ATLAS_DB=borbolelala-estoque] \
 *     node scripts/atlas-migrate.js [--dry-run] [--force]
 *
 * Segurança:
 *   - nunca imprime as URIs;
 *   - aborta se o destino já tiver documentos (a menos que --force);
 *   - valida contagem de documentos por coleção ao final.
 */
'use strict';

const { MongoClient } = require('mongodb');

const OLD = process.env.ATLAS_URI_OLD;
const NEW = process.env.ATLAS_URI_NEW;
const DB = process.env.ATLAS_DB || 'borbolelala-estoque';
const DRY = process.argv.includes('--dry-run');
const FORCE = process.argv.includes('--force');

function fail(msg) {
  console.error(`ERRO: ${msg}`);
  process.exit(1);
}

if (!OLD) fail('ATLAS_URI_OLD ausente');
if (!NEW && !DRY) fail('ATLAS_URI_NEW ausente');

function redact(err) {
  // Remove credenciais/URLs de mensagens de erro antes de logar.
  return String(err && err.message ? err.message : err).replace(/mongodb(\+srv)?:\/\/[^\s"']+/g, 'mongodb://<redacted>');
}

async function main() {
  const clientOpts = { serverSelectionTimeoutMS: 15000, connectTimeoutMS: 15000 };
  const oldClient = new MongoClient(OLD, clientOpts);
  await oldClient.connect();
  const oldDb = oldClient.db(DB);
  const cols = await oldDb.listCollections({}, { nameOnly: true }).toArray();
  const names = cols.map((c) => c.name).sort();

  console.log(`origem: ${names.length} coleção(ões) em ${DB}`);
  let total = 0;
  for (const name of names) {
    const n = await oldDb.collection(name).countDocuments();
    total += n;
    console.log(`  - ${name}: ${n}`);
  }
  console.log(`total de documentos: ${total}`);

  if (DRY) {
    await oldClient.close();
    console.log('dry-run: nada foi escrito');
    return;
  }

  const newClient = new MongoClient(NEW, clientOpts);
  await newClient.connect();
  const newDb = newClient.db(DB);
  const existing = (await newDb.listCollections({}, { nameOnly: true }).toArray()).map((c) => c.name);
  const nonEmpty = [];
  for (const name of existing) {
    if (await newDb.collection(name).countDocuments() > 0) nonEmpty.push(name);
  }
  if (nonEmpty.length && !FORCE) {
    await oldClient.close();
    await newClient.close();
    fail(`destino já tem dados em: ${nonEmpty.join(', ')} (use --force para sobrescrever)`);
  }

  for (const name of names) {
    const src = oldDb.collection(name);
    const dst = newDb.collection(name);
    const docs = await src.find({}).toArray();
    if (docs.length) {
      await dst.insertMany(docs, { ordered: false });
    } else {
      try { await newDb.createCollection(name); } catch (e) { if (e.codeName !== 'NamespaceExists') throw e; }
    }
    const idx = await src.indexes();
    for (const i of idx) {
      if (i.name === '_id_') continue;
      const { key, name: idxName, v, ns, ...opts } = i;
      try {
        await dst.createIndex(key, { name: idxName, ...opts });
      } catch (e) {
        if (e.codeName !== 'IndexOptionsConflict' && e.codeName !== 'IndexKeySpecsConflict') throw e;
      }
    }
    const got = await dst.countDocuments();
    const want = await src.countDocuments();
    console.log(`  ${name}: ${got}/${want}${got === want ? ' ok' : ' DIVERGENTE'}`);
    if (got !== want) fail(`contagem divergente em ${name}`);
  }

  await oldClient.close();
  await newClient.close();
  console.log('migração concluída');
}

main().catch((e) => { console.error(`ERRO: ${redact(e)}`); process.exit(1); });
