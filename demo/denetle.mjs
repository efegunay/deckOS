// Kod haritasını projeyle karşılaştırır.
//   node demo/denetle.mjs             haritayı denetler, hata varsa 1 ile çıkar
//   node demo/denetle.mjs gorev       commit edilmemiş değişikliklerden görev kaydı iskeleti yazar
//   node demo/denetle.mjs gecmis 20   son 20 commit için görev kaydı iskeleti yazar
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const dir = path.dirname(fileURLToPath(import.meta.url));
const git = (...a) => execFileSync('git', ['-c', 'core.quotePath=false', ...a], {cwd: root ?? dir, encoding: 'utf8', maxBuffer: 1e9, stdio: ['ignore', 'pipe', 'pipe']});
let root;
root = git('rev-parse', '--show-toplevel').trim();
const here = path.relative(fs.realpathSync(root), fs.realpathSync(dir)).split(path.sep).join('/') + '/';
const mode = process.argv[2];
const lines = s => s.split('\n').filter(Boolean);
const numstat = s => lines(s).map(l => l.split('\t')).map(([a, d, ...p]) => [p.join('\t'), +a || 0, +d || 0]);
const skeleton = (commit, tarih, dosyalar) => ({baslik: '', commit, tarih, once: '', sonra: '', dosyalar: dosyalar.filter(d => !d[0].startsWith(here))});

if (mode === 'gecmis') {
  const out = git('log', '-n', String(+process.argv[3] || 20), '--no-renames', '--numstat', '--date=short', '--format=%x01%s%x02%ad');
  const list = out.split('\x01').filter(Boolean).map(b => {
    const [head, ...rest] = b.split('\n'), [commit, tarih] = head.split('\x02');
    return skeleton(commit, tarih, numstat(rest.join('\n')));
  });
  console.log(JSON.stringify(list, null, 1));
  process.exit();
}

const ctx = {window: {}};
vm.runInNewContext(fs.readFileSync(path.join(dir, 'harita.js'), 'utf8'), ctx);
const {haric = [], yapi, files, akislar, gorevler} = ctx.window.HARITA;
const skip = p => p.startsWith(here) || haric.some(h => p.startsWith(h));

if (mode === 'gorev') {
  const yeni = lines(git('ls-files', '--others', '--exclude-standard')).filter(p => !skip(p))
    .map(p => [p, fs.readFileSync(path.join(root, p), 'utf8').split('\n').length - 1, 0]);
  const d = new Date(), iki = n => String(n).padStart(2, '0');
  console.log(JSON.stringify(skeleton('', `${d.getFullYear()}-${iki(d.getMonth() + 1)}-${iki(d.getDate())}`, [...numstat(git('diff', 'HEAD', '--no-renames', '--numstat')).filter(x => !skip(x[0])), ...yeni]), null, 1));
  process.exit();
}

const hata = [], uyari = [];
const actual = new Set(lines(git('ls-files', '--cached', '--others', '--exclude-standard')).filter(p => !skip(p) && fs.existsSync(path.join(root, p))));
for (const p of actual) if (!files[p]) hata.push(`Haritada yok: ${p}`);
const ids = new Set();
for (const [p, f] of Object.entries(files)) {
  if (!actual.has(p)) { hata.push(`Projede artık yok: ${p}`); continue; }
  if (!f.kisa || !f.ozet) hata.push(`kisa veya ozet boş: ${p}`);
  const parts = f.parcalar ?? [];
  if (!parts.length) continue;
  const src = fs.readFileSync(path.join(root, p), 'utf8'), have = new Set(src.split(/\r?\n/).map(l => l.trim()));
  for (const x of parts) {
    const id = `${p}#${x.ad}`;
    if (ids.has(id)) hata.push(`İki kez yazılmış: ${id}`);
    ids.add(id);
    if (!x.ne || !x.sozde?.length || !x.kod?.length) hata.push(`ne, sozde veya kod boş: ${id}`);
    if (!src.includes(x.ad.split('.').pop())) hata.push(`Dosyada bu ad geçmiyor: ${id}`);
    for (const l of x.kod ?? []) if (l !== '…' && !have.has(l.trim())) hata.push(`Kod parçası eski: ${id}: ${l.trim()}`);
  }
  const known = new Set(parts.map(x => x.ad.split('.').pop()));
  const shown = parts.flatMap(x => x.kod ?? []).join('\n');
  for (const m of src.matchAll(/^\s*(?:[\w@()]+\s+)*(?:func|function|def|fn|fun)\s+([A-Za-z_]\w*)/gm)) if (!known.has(m[1]) && !shown.includes(m[0].trim())) uyari.push(`Haritada olmayan fonksiyon: ${p}#${m[1]}`);
}
const ref = (id, where) => { if (id.includes('#') && !ids.has(id)) hata.push(`Kopuk bağlantı: ${where} → ${id}`); };
for (const [p, f] of Object.entries(files)) for (const x of f.parcalar ?? []) for (const c of x.cagirir ?? []) ref(c, `${p}#${x.ad}`);
for (const a of akislar) for (const [id] of a.adimlar) if (id) { if (!id.includes('#')) hata.push(`Akış adımı yol#ad biçiminde değil: ${id}`); ref(id, `akış "${a.ad}"`); }
for (const p of [...yapi.yollar.flatMap(y => y.dosyalar), ...(yapi.ortak ?? [])]) if (!files[p]) hata.push(`Genel yapıda bilinmeyen dosya: ${p}`);
for (const g of gorevler) if (!g.baslik || !g.sonra || !/^\d{4}-\d\d-\d\d$/.test(g.tarih)) hata.push(`Görev kaydı eksik: ${g.baslik || g.commit}`);
let son = '';
try { son = git('log', '-1', '--format=%s').trim(); } catch {}
if (son && !gorevler.some(g => g.commit === son)) uyari.push(`Son commit görev listesinde yok: ${son}`);

for (const u of new Set(uyari)) console.log('UYARI ' + u);
for (const h of new Set(hata)) console.log('HATA  ' + h);
console.log(hata.length ? `${hata.length} hata bulundu.` : `Harita güncel: ${actual.size} dosya, ${ids.size} parça, ${gorevler.length} görev.`);
process.exit(hata.length ? 1 : 0);
