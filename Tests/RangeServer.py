"""只监听回环地址，让真实 URLSession 同时访问两个主机名。"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import subprocess
import sys
import threading
import time

payload = bytes(range(251)) * 8192


class MediaHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        start, end = map(int, self.headers["Range"][6:].split("-"))
        assert 0 <= start <= end < len(payload)
        body = payload[start:end + 1]
        if self.path == "/slow" and len(body) > 32768:
            time.sleep(2)
        if self.path == "/different":
            body = bytes(len(body))
        total = end if self.path == "/invalid" else len(payload)
        self.send_response(206)
        self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass  # 竞速落败或校验失败时客户端会提前关闭连接。

    def log_message(self, *args):
        pass


with ThreadingHTTPServer(("127.0.0.1", 0), MediaHandler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    result = subprocess.run([sys.argv[1], str(server.server_port)], timeout=60)
    sys.exit(result.returncode)
