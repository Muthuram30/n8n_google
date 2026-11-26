const fs=require('fs');
const path=require('path');
const root=process.argv[2];
const w=JSON.parse(fs.readFileSync(path.join(root,'q8Hl7Ba6n0kid8vn.json'),'utf8').replace(/^\uFEFF/,''));
const policy=fs.readFileSync(path.join(__dirname,'priority.js'),'utf8').split('module.exports')[0];
const validation=w.nodes.find(n=>n.name==='Validate Assistant Action');
if(validation.parameters.jsCode.includes('if(ownerText) parsed.priority=priority(ownerText)')){
 fs.writeFileSync(path.join(root,'assistant-candidate.json'),JSON.stringify(w,null,2));
 console.log('Priority policy already configured');process.exit(0);
}
validation.parameters.jsCode=policy+'\n'+validation.parameters.jsCode.replace('const labels = {',`let ownerText='';
for(const name of ['When Executed by Another Workflow','Manual Gmail Test Input']) {
 try { const j=$(name).first().json; if(typeof j.text==='string' && j.text.trim()) { ownerText=j.text; break; } } catch {}
}
if(ownerText) parsed.priority=priority(ownerText);
const labels = {`);
const classifier=w.nodes.find(n=>n.name==='Ollama Action Classifier');
classifier.parameters.jsonBody=classifier.parameters.jsonBody.replace('priority must be low, medium, or high.', 'priority must be low, medium, or high. Low: routine read/search or explicit no rush/not urgent. Medium: ordinary create/edit/send with no urgency. High: explicit urgent/ASAP/immediately/high priority. Respect explicit low priority and not urgent over urgent keywords. Examples: show unread emails -> low; create meeting tomorrow -> medium; urgently send update -> high; not urgent send later -> low.');
const actions=['gmail_read','gmail_summarize','gmail_draft','gmail_send','gmail_reply','calendar_read','calendar_availability','calendar_create','calendar_update','calendar_cancel','calendar_meet','unsupported'];
const schema={type:'object',properties:{action:{type:'string',enum:actions},params:{type:'object'},priority:{type:'string',enum:['low','medium','high']}},required:['action','params','priority'],additionalProperties:false};
classifier.parameters.jsonBody=classifier.parameters.jsonBody.replace('format: "json"','format: '+JSON.stringify(schema));
const priv=w.nodes.find(n=>n.name==='Validate Private Assistant Input');
priv.parameters.jsCode=priv.parameters.jsCode.replace("priority:'medium'","priority:['low','medium','high'].includes(b.priority)?b.priority:'medium'");
fs.writeFileSync(path.join(root,'assistant-candidate.json'),JSON.stringify(w,null,2));
// Execute the real validator with linked owner text, no Google nodes.
for(const [text,expected] of [['show unread emails','low'],['create a meeting tomorrow','medium'],['Urgent send update','high'],['not urgent send later','low']]){
 const f=new Function('$json','$',validation.parameters.jsCode);
 const result=f({message:{content:JSON.stringify({action:'gmail_read',params:{},priority:'high'})}},()=>({first:()=>({json:{text}})}));
 if(result.json.priority!==expected)throw Error('Validator priority regression');
}
console.log('Real n8n validator: 4 priority cases passed');
