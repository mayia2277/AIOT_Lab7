#!/usr/bin/env python3
"""Reproducible Lab7 report from the frozen 36-run Android CSV; stdlib only."""
import argparse
import csv
import hashlib
import html
import statistics
import unicodedata
from collections import defaultdict
from pathlib import Path

LENGTHS = ("短", "中", "长")
REF_ASR = (
    "你好，请帮我记录今天的学习任务。",
    "今天下午，我们需要完成小组讨论，整理会议记录，并制定下一阶段的学习计划。",
    "今天下午我们召开了一次小组会议，主要讨论智能学习辅助设备的功能设计和开发进度。接下来，我们需要完成语音识别、语音合成以及人工智能对话功能，并对端侧和服务器侧的响应速度进行测试，最后整理实验数据，完成课程实验报告。",
)
REF_TTS = (
    "你好，我正在测试语音合成功能。",
    "今天我们主要测试智能助手的语音识别和语音合成功能，并比较端侧与服务器侧的响应速度和运行效果。",
    REF_ASR[2],
)
ENGINES = {("ASR","local"): "Vosk", ("ASR","server"): "Whisper",
           ("TTS","local"): "Android TTS", ("TTS","server"): "SAPI5"}

def norm(s):
    return "".join(c for c in s if not c.isspace() and not unicodedata.category(c).startswith("P"))

def distance(a,b):
    dp=list(range(len(b)+1))
    for i,x in enumerate(a,1):
        row=[i]
        for j,y in enumerate(b,1):
            row.append(min(row[-1]+1,dp[j]+1,dp[j-1]+(x!=y)))
        dp=row
    return dp[-1]

def num(v):
    return float(v) if v not in (None,"") else None

def avg(rows,field):
    n=[num(r.get(field)) for r in rows if r.get("success","").lower()=="true"]
    return statistics.mean(x for x in n if x is not None) if any(x is not None for x in n) else None

def fmt(v,dec=1):
    return "—" if v is None else f"{v:,.{dec}f}"

def cer(rows):
    good=[r for r in rows if r["success"].lower()=="true" and r["reference_chars"]!=""]
    d=sum(int(r["reference_chars"]) for r in good)
    return 100*sum(int(r["edit_distance"]) for r in good)/d if d else None

def render_table(headers, rows):
    esc=lambda x: html.escape(str(x))
    return "<table><thead><tr>"+"".join("<th>"+esc(h)+"</th>" for h in headers)+"</tr></thead><tbody>"+"".join("<tr>"+"".join("<td>"+esc(v)+"</td>" for v in row)+"</tr>" for row in rows)+"</tbody></table>"

def chart(title, pairs, unit):
    maxv=max(v for _,a,b in pairs for v in (a,b) if v is not None) or 1
    out=[f"<section class='chart'><h3>{html.escape(title)}</h3><p class='legend'><span>端侧</span><span>服务器侧</span></p>"]
    for label,a,b in pairs:
        out.append(f"<div class='group'><b>{html.escape(label)}</b>")
        for mode,v in (("local",a),("server",b)):
            if v is None:
                out.append("<div>—（未测量）</div>")
            else:
                out.append(f"<div class='barrow'><div class='track'><div class='bar {mode}' style='width:{100*v/maxv:.3f}%'></div></div><strong>{v:,.1f}{unit}</strong></div>")
        out.append("</div>")
    return "".join(out)+"</section>"

def main():
    root=Path(__file__).resolve().parent
    parser=argparse.ArgumentParser()
    parser.add_argument("--input",type=Path,default=root.parent/"experiment_results"/"Lab7_Formal_Experiment_36.csv")
    parser.add_argument("--output",type=Path,default=root/"reports")
    args=parser.parse_args()
    src=args.input.resolve()
    with src.open(encoding="utf-8-sig",newline="") as f:
        reader=csv.DictReader(f)
        fields=reader.fieldnames
        rows=list(reader)
    if len(rows)!=36 or len({r["id"] for r in rows})!=36:
        raise ValueError("Expected exactly 36 unique formal records")
    by=defaultdict(list)
    counts=defaultdict(int)
    enriched=[]
    for r in sorted(rows,key=lambda x:x["timestamp"]):
        kind,mode=r["type"].upper(),r["mode"].lower()
        key=(kind,mode)
        if key not in ENGINES:
            raise ValueError(f"Unexpected group {key}")
        i=counts[key]
        if i>=9: raise ValueError("More than 9 rows in group")
        group=i//3
        counts[key]+=1
        reference=(REF_ASR if kind=="ASR" else REF_TTS)[group]
        if kind=="TTS" and norm(r["text"])!=norm(reference):
            raise ValueError("Unexpected TTS corpus/order")
        if kind=="ASR" and not (0.65*len(norm(reference))<=len(norm(r["text"]))<=1.4*len(norm(reference))):
            raise ValueError("Unexpected ASR corpus/order; inspect source before mapping")
        errors=distance(norm(reference),norm(r["text"])) if kind=="ASR" else None
        n=len(norm(reference)) if kind=="ASR" else None
        inf,rec=num(r["inference_ms"]),num(r["recording_ms"])
        rtf=inf/rec if kind=="ASR" and mode=="server" and inf is not None and rec and rec>0 else None
        r.update({
            "platform":"android",
            "device":"Android Emulator (Medium Phone, API 37, x86_64)",
            "corpus_length":LENGTHS[group],
            "repeat":str(i%3+1),
            "reference_text":reference,
            "reference_chars":str(n) if n is not None else "",
            "edit_distance":str(errors) if errors is not None else "",
            "cer":f"{errors/n:.8f}" if n else "",
            "rtf":f"{rtf:.8f}" if rtf is not None else "",
            "audio_transfer_bytes":"0" if mode=="local" else r["audio_bytes"],
            "measurement_note":("现场分别朗读；首次非空结果与停止后耗时分别记录" if kind=="ASR" and mode=="local" else
                "现场分别朗读；HTTP录音后识别；RTF=推理耗时/录音时长" if kind=="ASR" else
                "同一文本；完整耗时包括播放，未单独测量音频时长")
        })
        enriched.append(r)
        by[(kind,mode,group)].append(r)
    if set(counts)!=set(ENGINES) or any(n!=9 for n in counts.values()):
        raise ValueError("Expected 9 rows per type/mode")
    args.output.mkdir(parents=True,exist_ok=True)
    out=args.output/"compare_20261221.csv"
    extra=[k for k in enriched[0] if k not in fields]
    with out.open("w",encoding="utf-8-sig",newline="") as f:
        w=csv.DictWriter(f,fieldnames=fields+extra)
        w.writeheader();w.writerows(enriched)
    asr=[];tts=[];corpus=[];pairs=defaultdict(list)
    for i,length in enumerate(LENGTHS):
        for mode in ("local","server"):
            a=by[("ASR",mode,i)]; t=by[("TTS",mode,i)]
            asr.append([length,ENGINES["ASR",mode],len(a),fmt(avg(a,"recording_ms")),fmt(avg(a,"startup_ms")) if mode=="local" else "不适用",fmt(avg(a,"end_to_end_ms")),fmt(avg(a,"inference_ms")),fmt(avg(a,"rtf"),3),fmt(cer(a),2),fmt(avg(a,"audio_transfer_bytes"),0)])
            tts.append([length,ENGINES["TTS",mode],len(t),fmt(avg(t,"startup_ms")),fmt(avg(t,"complete_ms")),fmt(avg(t,"synthesis_ms")),fmt(avg(t,"request_ms")),fmt(avg(t,"audio_transfer_bytes"),0)])
        l,s=by["ASR","local",i],by["ASR","server",i]
        tl,ts=by["TTS","local",i],by["TTS","server",i]
        pairs["asr"].append((length,avg(l,"end_to_end_ms"),avg(s,"end_to_end_ms")))
        pairs["cer"].append((length,cer(l),cer(s)))
        pairs["tts"].append((length,avg(tl,"startup_ms"),avg(ts,"startup_ms")))
        corpus.append([length,REF_ASR[i],REF_TTS[i]])
    all_local=[r for r in enriched if r["type"].upper()=="ASR" and r["mode"].lower()=="local"]
    all_server=[r for r in enriched if r["type"].upper()=="ASR" and r["mode"].lower()=="server"]
    successes=sum(r["success"].lower()=="true" for r in enriched)
    sha=hashlib.sha256(src.read_bytes()).hexdigest()
    hp=args.output/"compare_20261221.html"
    css="""*{box-sizing:border-box}body{margin:0;background:#f2f6f5;color:#16332e;font:15px/1.55 'Microsoft YaHei',Arial,sans-serif}main{max-width:1220px;margin:auto;padding:36px 24px 64px}h1{font-size:32px;margin:0 0 8px}h2{font-size:22px;margin-top:32px}h3{font-size:16px;margin:0 0 10px}.sub,.note{color:#506760}.cards,.charts{display:grid;gap:14px;grid-template-columns:repeat( auto-fit,minmax(260px,1fr))}.card,.chart{background:white;border:1px solid #d9e7e3;padding:20px;border-radius:12px}.card strong{display:block;font-size:30px;color:#08786b}.legend{display:flex;gap:16px;font-size:13px}.legend span:before{content:'';display:inline-block;width:11px;height:11px;border-radius:2px;margin-right:6px;background:#08786b}.legend span+span:before{background:#5877b2}.group{margin:12px 0}.barrow{display:flex;align-items:center;gap:8px;margin:4px 0}.track{flex:1;height:15px;background:#eef3f0;border-radius:4px;overflow:hidden}.bar{height:100%;min-width:0}.bar.local{background:#08786b}.bar.server{background:#5877b2}.barrow strong{width:88px;font-size:12px;text-align:right}table{width:100%;border-collapse:collapse;background:white;font-size:13px;margin:12px 0}td,th{padding:9px;text-align:left;border-bottom:1px solid #e3ebe8;vertical-align:top}th{background:#deede8}.wrap{overflow-x:auto}.note{background:#fff;padding:15px;border-left:4px solid #08786b}code{overflow-wrap:anywhere}@media print{body{background:white}main{padding:12px}section,table{break-inside:avoid}}"""
    doc=f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Lab7 正式性能对比报告</title><style>{css}</style></head><body><main>
    <h1>Lab 7 · 正式 ASR / TTS 性能对比</h1><p class="sub">2026-12-21 · Android 模拟器 · 短、中、长语料各3次 × 4种模式</p>
    <div class="cards"><div class="card">正式记录<strong>{len(enriched)}</strong>4组各9条</div><div class="card">执行成功率<strong>{100*successes/36:.1f}%</strong>{successes}/36（非文字准确率）</div><div class="card">ASR 汇总 CER<strong>{cer(all_local):.2f}% / {cer(all_server):.2f}%</strong>Vosk / Whisper；按参考字数加权</div></div>
    <h2>性能概览</h2><div class="charts">{chart("ASR 停止后耗时",pairs["asr"]," ms")}{chart("ASR 字符错误率 CER",pairs["cer"],"%")}{chart("TTS 播放启动时延",pairs["tts"]," ms")}</div>
    <p class="note">Vosk 为录音期间识别，Whisper 为停止后上传并识别，两者停止后耗时不可等同为模型纯推理速度；ASR 两端是分别现场朗读而非同一录音。各图内部统一比例，图间比例独立。</p>
    <h2>ASR 分语料性能（成功记录均值）</h2><div class="wrap">{render_table(["语料","引擎","次数","录音 ms","首条结果 ms","停止后 ms","推理 ms","RTF","CER %","音频传输 B"],asr)}</div>
    <h2>TTS 分语料性能（成功记录均值）</h2><div class="wrap">{render_table(["语料","引擎","次数","启动 ms","完整 ms","合成 ms","HTTP ms","音频传输 B"],tts)}</div>
    <h2>测试语料</h2>{render_table(["长度","ASR 参考文本","TTS 输入文本"],corpus)}
    <h2>指标口径与限制</h2><ul><li>CER 为移除空白和 Unicode 标点后，最小编辑距离（替换、插入、删除之和）除以参考文本字数；每组按字数汇总。</li><li>RTF 仅服务器 ASR 可计算：每条推理耗时除以录音时长，再取均值。端侧 ASR 未单独测量纯推理耗时；TTS 未单独保存音频时长，故不填 RTF。</li><li>端侧音频网络传输为0（由本地处理架构确定，非抓包测得）；服务器传输指标是上传/下载音频文件字节数，不含协议头，也非原始 PCM 字节数。</li><li>TTS 完整耗时含播放，启动时延为播放回调；服务器 ASR 无流式首条结果。后续新增 WebSocket 和 Windows 测试不属于本次正式样本。</li><li>设备为 Android Emulator Medium Phone（API 37，x86_64）；不是 Android 真机。未做同一音频严格对照，无统计推断或普遍性能保证。</li></ul>
    <h2>数据来源与复现</h2><p>原始文件：{html.escape(src.name)}（保留不变）；SHA-256：<code>{sha}</code>。语料按各模式内时间顺序分为3组，每组3条。</p><p>明细：<a href="compare_20261221.csv">compare_20261221.csv</a>；生成脚本：generate_lab7_report.py。</p></main></body></html>"""
    hp.write_text(doc,encoding="utf-8")
    print("Records:",len(enriched),"Success:",successes)
    print("CER local/server:",fmt(cer(all_local),2),fmt(cer(all_server),2))
    for p in (out,hp): print("Created:",p)

if __name__=="__main__":
    main()
