public with sharing class M07Achievements {
    // Lifetime awards. Persist keys once per profile. No bonus XP by default.
    public static Set<String> unlock(Set<Date> recordedDates,Date startDay,Date asOf,M07Engine.Rules r,Set<String> existing) {
        M07Consistency.Stats stats=M07Consistency.calculate(recordedDates,startDay,asOf);
        Set<String> awards=new Set<String>();
        if(stats.mostRecent!=null)awards.add('FIRST_CHECKIN');
        if(stats.longestStreak>=r.streakAward)awards.add('STREAK_'+r.streakAward);
        Date prior;
        for(Date dt:recordedDates)if(dt>=startDay && dt<asOf && (prior==null || dt>prior))prior=dt;
        if(recordedDates.contains(asOf) && prior!=null && prior.daysBetween(asOf)>r.returnGap)awards.add('RETURN');
        awards.removeAll(existing);
        return awards;
    }
    public static Set<String> milestones(List<M07Insights.Notice> signals,Map<String,String> mastered,Set<String> existing){
        Set<String> result=new Set<String>();
        for(M07Insights.Notice signal:signals){
            if(signal.kind=='Improvement' && signal.subject=='MPDS')result.add('SELF_DISCIPLINE');
            if(signal.kind=='Stable' && signal.subject=='BALANCE')result.add('BALANCED_LIFE');
            if(signal.kind=='Improvement' && signal.subject=='CONTROL')result.add('ACCEPTANCE');
        }
        for(String k:mastered.keySet())if(mastered.get(k)=='Mastered')result.add('MASTERED-'+k);
        result.removeAll(existing);
        return result;
    }
}
