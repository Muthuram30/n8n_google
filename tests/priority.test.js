const assert=require('node:assert/strict');
const {priority}=require('../priority');
const cases=[['show unread emails','low'],['list tomorrow calendar','low'],['URGENT send this update','high'],['please do this ASAP','high'],['not urgent: prepare the report','low'],['low priority: send it tomorrow','low'],['normal priority: urgent subject line','high'],['priority: medium schedule meeting','medium'],['create a meeting tomorrow','medium'],['whenever: check mail','low'],['delete disposable file','medium'],['high priority check mail','high']];
for(const [s,p] of cases)assert.equal(priority(s),p,s);
console.log(`${cases.length} priority policy cases passed`);
