const fs=require('fs');
const w=JSON.parse(fs.readFileSync(process.argv[2],'utf8').replace(/^\uFEFF/,''));
const expression=w.nodes.find(n=>n.name==='Ollama Action Classifier').parameters.jsonBody;
const make=new Function('$json','return ('+expression.slice(3,-2)+')');
const cases=[['Read unread emails','low'],['Create a meeting tomorrow at 5 PM for 30 minutes titled Demo','medium'],['Urgently search my unread emails now','high'],['Not urgent: create a meeting tomorrow at 5 PM for 30 minutes titled Demo','low']].map(([text,expected])=>({text,expected,body:make({text})}));
fs.writeFileSync(process.argv[3],JSON.stringify(cases));
