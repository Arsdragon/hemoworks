"""Offline validation. All numbers and native file placeholders are temporary fixtures."""
from pathlib import Path
import csv
import json
import tempfile
import unittest
import zipfile
import steam_prepare as kit


class SteamPrep(unittest.TestCase):
    values = dict(app_id='101',dlc_id='102',windows_depot='201',linux_depot='202')

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='hemo-test-')
        self.addCleanup(self.tmp.cleanup)
        self.dest = Path(self.tmp.name)

    def test_draft(self):
        draft = kit.ids(dict.fromkeys(kit.REQUIRED_IDS))
        kit.scripts(self.dest,draft)
        contents = (self.dest/'scripts/app_build.vdf.in').read_text()
        self.assertIn('"Preview" "1"',contents)
        self.assertNotIn('SetLive',contents)
        self.assertIn('@APP_ID@',contents)
        self.assertFalse(list(self.dest.glob('scripts/*.vdf')))
        achievements = kit.review(self.dest)
        self.assertEqual(len(achievements),18)
        with (self.dest/'review/auto-cloud.csv').open(encoding='utf-8-sig') as f:
            rows = list(csv.DictReader(f))
            self.assertTrue(all(row['Subdirectory']=='HEMOWORKS/steam/{64BitSteamID}' for row in rows))
            files = {row['Pattern'] for row in rows}
        self.assertEqual(len(rows),20)
        self.assertEqual(len(files),20)
        self.assertIn('save_lesson.json',files)
        self.assertIn('save_return.json',files)
        self.assertIn('save_manual.json',files)
        self.assertIn('practice_ward_ark_heart.json',files)
        self.assertIn('practice_wings.json',files)
        for name in files:
            self.assertTrue(name.endswith('.json'))
            self.assertNotRegex(name,r'settings|support|\*|log|\.\.|[/\\]')
        (self.dest/'content/windows/forbidden.key').write_text('test marker')
        target = self.dest/'fake.zip'
        kit.bundle(self.dest,target)
        with zipfile.ZipFile(target) as z:
            self.assertFalse(any('forbidden' in key for key in z.namelist()))

    def test_fields(self):
        for bad in [None,'','123;','001','2147.7','0','-1','4294967296']:
            with self.assertRaises(ValueError):
                kit.ids(dict(self.values,app_id=bad))
        for field in [{'app_id':'102'}, {'linux_depot':'201'}]:
            with self.assertRaises(ValueError):
                kit.ids(dict(self.values,**field))
        self.assertEqual(kit.ids(self.values),self.values)

    def test_staging(self):
        original = {p:(kit.ROOT/p).read_bytes() for p in ['data/support.json','project.godot','export_presets.cfg']}
        rt = self.dest/'local'
        rt.mkdir()
        kit.scripts(self.dest,kit.ids(self.values))
        with self.assertRaises(ValueError):
            kit.stage(self.dest,self.values,rt)
        for _,_,template,lib in kit.PLATFORMS.values():
            for name in [template,lib,'GodotSteam-LICENSE.txt']:
                (rt/name).write_text('inert fixture')
        project = kit.stage(self.dest,self.values,rt)
        cfg = json.loads((project/'data/support.json').read_text())
        self.assertEqual((cfg['steam_app_id'],cfg['supporter_dlc_app_id']),(101,102))
        for path,data in original.items():
            self.assertEqual((kit.ROOT/path).read_bytes(),data)
        presets = (project/'export_presets.cfg').read_text()
        self.assertNotIn('Android',presets)
        self.assertEqual(presets.count('custom_features="steam"'),2)
        self.assertIn('initialize_on_startup=false',(project/'project.godot').read_text())
        self.assertIn('HEMOWORKS/steam/bootstrap',(project/'project.godot').read_text())
        for private in ['.git','.godot','tools','support','steam_appid.txt','assets/branding/steam','local-signing']:
            self.assertFalse((project/private).exists())
        self.assertTrue((project/'scripts/ui/steam_support.gd').is_file())
        vdf = (self.dest/'scripts/app_build.vdf').read_text()
        self.assertIn('"Preview" "1"',vdf)
        self.assertNotIn('@',vdf)
        self.assertNotIn('SetLive',vdf)
        self.assertEqual(vdf.count('"FileMapping"'),2)
        with self.assertRaises(ValueError):
            kit.bundle(self.dest,self.dest/'private.zip')


if __name__ == '__main__':
    unittest.main()
