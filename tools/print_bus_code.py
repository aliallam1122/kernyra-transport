#!/usr/bin/env python3
"""Render a pilot bus QR as a standalone A4 HTML sheet and SVG.
Optional dependency: qrcode==8.2. The API must be running.
"""
import argparse
import base64
import html
import json
from pathlib import Path
from urllib.request import urlopen
from urllib.parse import quote
import qrcode
import qrcode.image.svg

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--bus',default='bus04')
    parser.add_argument('--api',default='http://127.0.0.1:8787')
    parser.add_argument('--out',default='design/print')
    args=parser.parse_args()
    root=Path(__file__).resolve().parent.parent
    with urlopen(args.api+'/bus-qr?bus='+quote(args.bus),timeout=10) as response:
        bus=json.load(response)
    out=Path(args.out);out.mkdir(parents=True,exist_ok=True)
    image=qrcode.make(bus['token'],image_factory=qrcode.image.svg.SvgPathImage,border=4)
    svg=image.to_string().decode()
    (out/(args.bus+'-boarding.svg')).write_text(svg)
    qr='data:image/svg+xml;base64,'+base64.b64encode(svg.encode()).decode()
    logo='data:image/svg+xml;base64,'+base64.b64encode((root/'app/assets/brand/logo.svg').read_bytes()).decode()
    symbol='data:image/svg+xml;base64,'+base64.b64encode((root/'app/assets/brand/symbol.svg').read_bytes()).decode()
    font=base64.b64encode((root/'app/assets/fonts/IBMPlexSansArabic-Regular.ttf').read_bytes()).decode()
    page='''<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><title>كود الباص — KERNYRA</title><style>
@font-face{font-family:Plex;src:url(data:font/ttf;base64,{{FONT}})}@page{size:A4;margin:16mm}*{box-sizing:border-box}body{font-family:Plex;color:#090f1e;margin:0;text-align:center;background:white}.brand{display:flex;gap:10px;justify-content:center;align-items:center;direction:ltr;margin:6mm auto 12mm}.brand .symbol{width:16mm;height:16mm}.brand .word{width:57mm;height:16mm}.rule{height:2px;background:linear-gradient(90deg,#27cff3,#765dfd);margin-bottom:10mm}h1{font-size:37px;margin:0 0 4mm}p{font-size:18px;margin:3mm 0}.bus{color:#506ffd;font-size:23px}.qr{display:block;width:107mm;height:107mm;margin:4mm auto}.instructions{background:#f5f7fa;border-radius:16px;padding:6mm;font-size:19px;line-height:2}.foot{font-size:12px;color:#7a8598;margin-top:9mm}.plate{font-size:19px;direction:rtl}</style><div class="brand"><img class="symbol" src="{{SYMBOL}}"><img class="word" src="{{LOGO}}"></div><div class="rule"></div><h1>سجّل ركوبك بنفسك</h1><p class="bus">{{BUSNAME}}</p><p class="plate">{{PLATE}}</p><img class="qr" src="{{QR}}" alt="كود الباص"><div class="instructions">افتح تطبيق KERNYRA<br>اختار «مسح كود الباص وتسجيل الركوب»<br>امسح الكود وانتظر رسالة تأكيد التسجيل</div><p class="foot">نسخة تجريبية • الباص له كود ثابت والركوب بيتسجّل لكل رحلة جارية بشكل منفصل.</p></html>'''
    for key,value in {'FONT':font,'SYMBOL':symbol,'LOGO':logo,'BUSNAME':html.escape(bus['name']),'PLATE':html.escape(bus['plate']),'QR':qr}.items():
        page=page.replace('{{'+key+'}}',value)
    (out/(args.bus+'-boarding.html')).write_text(page)
    print('Saved printable sheet:',out/(args.bus+'-boarding.html'))
if __name__=='__main__':main()
