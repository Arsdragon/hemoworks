// Convert the project's finished print plates to Steam asset sizes.
// Usage: node tools/steam_media.mjs PATH_TO_EXTRACTED_HEMOWORKS [OUTPUT]
// Requires ImageMagick 7. Never writes to the game's live menu or key art.
import {execFileSync} from 'node:child_process'
import {readFileSync, mkdirSync} from 'node:fs'
import {resolve, join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'

const root = fileURLToPath(new URL('../', import.meta.url))
if (!process.argv[2]) throw Error('Supply the HEMOWORKS folder inside HEMOWORKS-Art-236.zip')
const sources = resolve(process.argv[2])
const output = resolve(process.argv[3] ?? join(root, 'build', 'steam', 'branding'))
mkdirSync(output, {recursive:true})
const manifest = new Map()
for (const line of readFileSync(join(root, 'tools/art-manifest.tsv'),'utf8').trim().split(/\r?\n/).slice(1)) {
  const [id, path, , , , digest] = line.split('\t')
  manifest.set(Number(id), {path,digest})
}
const shapes = [
  ['header_capsule.png', 42, '920x430', 'South'],
  ['main_capsule.png', 42, '1232x706'],
  ['small_capsule.png', 38, '462x174'],
  ['vertical_capsule.png', 37, '748x896'],
  ['page_background.png', 233, '1438x810'],
  ['library_capsule.png', 37, '600x900'],
  ['library_header.png', 42, '920x430', 'South'],
  ['library_hero.png', 39, '3840x1240'],
  ['library_logo.png', 235, '1280x720', 'Alpha'],
  ['icon_512.png', 40, '512x512'],
  ['shortcut_icon.png', 40, '256x256'],
  ['app_icon.jpg', 40, '184x184'],
]
for (const [name, id, size, anchor='Center'] of shapes) {
  const {path, digest} = manifest.get(id)
  const source = join(sources,path)
  if (createHash('sha256').update(readFileSync(source)).digest('hex') !== digest)
    throw Error('Unexpected source plate ' + path)
  const args = anchor === 'Alpha'
    ? ['-resize', size, '-background','none','-gravity','Center','-extent',size]
    : ['-resize',size+'^','-gravity',anchor,'-extent',size,'-alpha','off']
  const target = join(output,name)
  execFileSync('magick',[source,'-colorspace','sRGB','-filter','Lanczos', ...args,'-strip','-depth','8',
    ...name.endsWith('.jpg') ? ['-sampling-factor','4:4:4','-quality','96'] : [],target])
  const got = execFileSync('magick',['identify','-format','%wx%h',target]).toString()
  if (got !== size) throw Error('Wrong dimensions for ' + name)
  console.log(id, name, got)
}
