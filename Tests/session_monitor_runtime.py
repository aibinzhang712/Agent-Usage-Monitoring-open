"""App-level regression: a still-open transcript and a fully disabled notification path.

Run after ./build.command. Uses temporary transcripts/state and never writes Codex sessions.
A separate menu-bar process is briefly started for each isolated profile and then stopped.
"""
from pathlib import Path
import os,json,time,datetime,subprocess,shutil,tempfile
project=Path(__file__).resolve().parents[1]
bin_dir=Path(subprocess.check_output(['swift','build','-c','release','--show-bin-path'],cwd=project,text=True).strip())
app=bin_dir/'CodexTrafficLightApp';cli=bin_dir/'codex-light-mxp'
results=[]
for forced in [False,True]:
 root=Path(tempfile.mkdtemp(prefix='pulse-held-writer-'))
 logs=root/'sessions';logs.mkdir(parents=True);state=root/'state.json'
 env=os.environ.copy();env.update(CODEX_PULSE_SESSION_ROOT=str(logs),CODEX_TRAFFIC_LIGHT_STATE_PATH=str(state),CODEX_PULSE_FORCE_POLLING='1' if forced else '0')
 output=(root/'app.log').open('w');p=subprocess.Popen([str(app), "-trackCodexActivity", "YES", "-usageDisplayMode", "menuBar"],env=env,stdout=output,stderr=output)
 samples=[]
 # Keep this descriptor open for the whole test, just like Codex's transcript writer.
 writer=(logs/'held-open.jsonl').open('a')
 def emit(payload,expected,kind='response_item'):
  at=time.time();record={'timestamp':datetime.datetime.fromtimestamp(at,datetime.timezone.utc).isoformat(timespec='milliseconds').replace('+00:00','Z'),'type':kind,'payload':payload}
  writer.write(json.dumps(record,ensure_ascii=False)+'\n');writer.flush()
  deadline=time.monotonic()+2
  while time.monotonic()<deadline:
   try:
    s=json.loads(state.read_text())
    if s['aggregate_state']==expected and s['updated_at']>=at-.002:
     delay=round((time.time()-at)*1000,1);samples.append({'state':expected,'ms':delay});return
   except (FileNotFoundError,json.JSONDecodeError):pass
   time.sleep(.01)
  raise AssertionError((forced,expected,state.read_text() if state.exists() else 'missing state'))
 try:
  emit({'type':'task_started'},'working','event_msg')
  for i in range(6):
   emit({'type':'message','role':'assistant','phase':'final_answer','content':[{'type':'output_text','text':'完成。'}]},'done')
   emit({'type':'message','role':'user','content':[{'type':'input_text','text':'继续'}]},'working')
  emit({'type':'function_call','name':'request_user_input_async','call_id':'q'},'waiting')
  emit({'type':'message','role':'user','content':[{'type':'input_text','text':'确认'}]},'working')
  emit({'type':'message','role':'assistant','phase':'final_answer','content':[{'type':'output_text','text':'完成。'}]},'done')
  subprocess.run([str(cli),'quit'],env=env,stdout=subprocess.DEVNULL,check=True);assert p.wait(timeout=3)==0
 finally:
  writer.close()
  if p.poll() is None:p.terminate();p.wait(timeout=5)
  output.close()
  shutil.rmtree(root)
 row={'forced_polling':forced,'max_ms':max(s['ms'] for s in samples),'mean_ms':round(sum(s['ms'] for s in samples)/len(samples),1),'samples':samples}
 results.append(row);print(json.dumps({k:v for k,v in row.items() if k!='samples'}),flush=True)
