extends RefCounted
static func critical(event:Array)->bool:
 return event[0] in ["supply","death","impulse","task"] or event[0]=="event" and event[2] in ["clash","clashWin","shieldBreak","stagger","daze","stun","killScore","assistScore","captureScore","buildScore","repairScore","structureScore","structureAssistScore","baseDamageScore","baseScore","hitConfirm"]
