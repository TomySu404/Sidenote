"""Loopback-only test double, using synthetic responses and no external requests."""
import json
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if self.path != '/v1/chat/completions':
            self.send_error(404)
            return
        if self.headers.get('Authorization') != 'Bearer local-test':
            self.send_error(401)
            return
        content = body['messages'][-1]['content']
        if body['model']=='invalid':
            reply = ''
        elif body["model"] == "budget-test":
            markers = ["questionmarker", "selectionmarker", "currentend", "marker128"]
            reply = "完整 [p.128]" if all(m in content for m in markers) and "应用截取片段" in content else "材料缺失"
        elif body["model"] == "depth-test":
            reply = "已读取 [p.128]" if "[p.128]" in content and "marker128" in content and "[p.129]" not in content else "页数错误"
        elif '三个竖线' in body['messages'][0]['content']:
            reply = '为什么远山偏蓝？|||沿途散射的蓝光进入眼睛。'
        elif '请只回复 OK' in str(content):
            reply = 'OK'
        elif '哈密顿算符' in str(content) and '[p.16]' in str(content):
            reply = '已收到补充资料 [p.16]'
        else:
            reply = '本地测试回复 [p.6]'
        if body.get('stream') and body['model'] != 'json-only':
            self.send_response(200)
            self.send_header('Content-Type', 'text/event-stream')
            self.end_headers()
            for index in range(0, len(reply), 3):
                chunk = {'choices': [{'delta': {'content': reply[index:index + 3]}}]}
                self.wfile.write(('data: ' + json.dumps(chunk) + '\n\n').encode())
                self.wfile.flush()
                time.sleep(0.045)
            self.wfile.write(b'data: [DONE]\n\n')
            return
        data=json.dumps({'choices':[{'message':{'content':reply}}]}).encode()
        self.send_response(200)
        self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(data)))
        self.end_headers()
        self.wfile.write(data)
ThreadingHTTPServer(('127.0.0.1',18762),Handler).serve_forever()
