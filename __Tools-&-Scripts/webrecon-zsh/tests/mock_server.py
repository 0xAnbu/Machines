#!/usr/bin/env python3
"""Deterministic local HTTP fixture used by integration tests."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/redirect'):
            self.send_response(302); self.send_header('Location', '/index.html'); self.end_headers(); return
        if self.path.startswith('/admin'):
            body = b'forbidden\n'
            self.send_response(403); self.send_header('Content-Type', 'text/plain'); self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body); return
        if self.path.startswith('/missing'):
            body = b'not found\n'
            self.send_response(404); self.send_header('Content-Type', 'text/plain'); self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body); return
        body = (b'<!doctype html>\n<!-- TODO: review authentication -->\n'
                b'<script src="/static/app.js"></script>\n'
                b'API route /api/v1/users sourceMappingURL=app.js.map\n'
                b'password="example-secret-token-value"\n'
                b'console.log("debug")\n')
        self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('X-Content-Type-Options', 'nosniff'); self.send_header('Content-Length', str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def log_message(self, *_): pass

if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(); parser.add_argument('--port', type=int, default=18765)
    args = parser.parse_args()
    ThreadingHTTPServer(('127.0.0.1', args.port), Handler).serve_forever()
