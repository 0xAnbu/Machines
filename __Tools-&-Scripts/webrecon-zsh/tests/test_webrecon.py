#!/usr/bin/env python3
"""Smoke/integration tests. Requires zsh, curl, jq and Python 3; no Internet needed."""
import os, shutil, socket, subprocess, tempfile, time, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'webrecon.zsh'

class WebreconTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not shutil.which('zsh'):
            raise unittest.SkipTest('zsh is not installed; cannot execute the required shell implementation')
        sock = socket.socket(); sock.bind(('127.0.0.1', 0)); cls.port = sock.getsockname()[1]; sock.close()
        cls.server = subprocess.Popen(['python3', str(ROOT/'tests/mock_server.py'), '--port', str(cls.port)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(.25)
    @classmethod
    def tearDownClass(cls):
        if hasattr(cls, 'server'): cls.server.terminate(); cls.server.wait(timeout=3)
    def run_tool(self, *args, env=None):
        return subprocess.run(['zsh', str(SCRIPT), *map(str,args)], text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    def test_help_version_registry(self):
        self.assertEqual(self.run_tool('--help').returncode, 0)
        self.assertIn('secrets', self.run_tool('--list-sections').stdout)
        self.assertIn('1.0.0', self.run_tool('--version').stdout)
    def test_fetch_cache_refresh_and_analysis(self):
        with tempfile.TemporaryDirectory() as td:
            cache, out = Path(td)/'cache', Path(td)/'reports'; url=f'http://127.0.0.1:{self.port}/index.html'
            first=self.run_tool('-u',url,'-c',cache,'-o',out,'-s','comments,secrets')
            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertIn('TODO', first.stdout); self.assertIn('[REDACTED]', first.stdout)
            records=list(cache.glob('origins/*/endpoints/*/metadata.json')); self.assertEqual(len(records),1)
            record=records[0].parent; self.assertTrue((record/'body.bin').exists()); self.assertTrue((record/'headers.txt').exists())
            second=self.run_tool('-u',url,'-c',cache,'-o',out,'-s','comments')
            self.assertEqual(second.returncode,0,second.stderr); self.assertIn('Cache: HIT',second.stdout)
            refresh=self.run_tool('-u',url,'-c',cache,'-o',out,'-r','-s','urls')
            self.assertEqual(refresh.returncode,0,refresh.stderr)
    def test_redirect_and_http_error_are_responses(self):
        with tempfile.TemporaryDirectory() as td:
            base=f'http://127.0.0.1:{self.port}'
            r=self.run_tool('-U',base+'/redirect',base+'/missing','-c',Path(td)/'c','-o',Path(td)/'o','-s','security')
            self.assertEqual(r.returncode,0,r.stderr); self.assertIn('HTTP Status: 302',r.stdout); self.assertIn('HTTP Status: 404',r.stdout)
    def test_invalid_section_and_conflict(self):
        self.assertEqual(self.run_tool('-u','http://127.0.0.1/','-s','not-real').returncode,2)
        self.assertEqual(self.run_tool('--no-cache','--cache-only','-u','http://127.0.0.1/').returncode,2)

if __name__ == '__main__': unittest.main(verbosity=2)
