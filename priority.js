// Only the owner's request is accepted here; never email/attachment content.
function priority(text) {
 const s=String(text||'').normalize('NFKC').toLowerCase().replace(/\s+/g,' ').trim();
 if(/\b(?:low priority|priority\s*:?\s*low|not urgent|no rush|whenever|non[- ]urgent)\b/.test(s)) return 'low';
 if(/\b(?:high priority|priority\s*:?\s*high|urgent|asap|immediately|emergency|critical)\b/.test(s)) return 'high';
 if(/\b(?:medium priority|priority\s*:?\s*medium|normal priority)\b/.test(s)) return 'medium';
 if(/^(?:please\s+)?(?:list|read|show|find|search|summarize|what(?:'s| is)|check (?:my )?calendar|unread emails)\b/.test(s)) return 'low';
 return 'medium';
}
module.exports={priority};
