public with sharing class M07Mastery {
    public class Progress {
        public Integer xp,minutes,level;
        public String mastery;
    }
    public static Progress calculate(Integer xp,Integer mins,Set<String> evidence,M07Engine.Rules r){
        M07Engine.check(xp>=0 && mins>=0 && r.levelStep>0,'Invalid skill totals.');
        Progress result=new Progress();result.xp=xp;result.minutes=mins;result.level=1+xp/r.levelStep;
        Integer prior=-1;
        for(M07Engine.Tier tier:r.mastery){
            M07Engine.check(tier.minXP>prior,'Mastery thresholds must increase.');
            prior=tier.minXP;
            if(xp>=tier.minXP && (tier.requiresEvidence!=true || evidence.contains(tier.name)))result.mastery=tier.name;
        }
        M07Engine.check(result.mastery!=null,'Missing starting mastery.');
        return result;
    }
    public static Integer replaceContribution(Integer total,Map<String,Integer> beforeMap,Map<String,Integer> afterMap,String subject){
        Integer prev=beforeMap.containsKey(subject)?beforeMap.get(subject):0;
        Integer nowValue=afterMap.containsKey(subject)?afterMap.get(subject):0;
        M07Engine.check(total>=prev && prev>=0 && nowValue>=0,'Invalid contribution.');
        return total-prev+nowValue;
    }
    public static Integer weeklyRemaining(M07Engine.Skill sk,Set<Date> practiceDates,Date day){
        if(sk.weeklyDays==null)return null;
        M07Engine.check(sk.weeklyDays>=0 && sk.weeklyDays<=7,'Weekly days must be 0 to 7.');
        Date monday=day.addDays(-Math.mod(Date.newInstance(1900,1,1).daysBetween(day),7));
        Integer countDone=0;
        for(Date dt:practiceDates)if(dt>=monday && dt<=day)countDone++;
        return Math.max(0,sk.weeklyDays-countDone);
    }
}
