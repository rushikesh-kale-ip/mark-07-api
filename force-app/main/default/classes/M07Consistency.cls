public with sharing class M07Consistency {
    public class Stats {
        public Integer currentStreak=0, longestStreak=0, logged=0, eligible=0;
        public Decimal percent;
        public Date mostRecent;
    }
    // Recompute from distinct dates. Today does not break a streak before it ends.
    public static Stats calculate(Set<Date> days,Date startDay,Date asOf){
        M07Engine.check(startDay!=null && asOf>=startDay,'Invalid tracking window.');
        Stats result=new Stats();
        List<Date> ordered=new List<Date>(days);ordered.sort();
        Date first=asOf.addDays(-6);
        if(first<startDay)first=startDay;
        result.eligible=first.daysBetween(asOf)+(days.contains(asOf)?1:0);
        Integer run=0;
        for(Date dt:ordered){
            if(dt<startDay || dt>asOf)continue;
            if(dt>=first)result.logged++;
            run=result.mostRecent!=null && result.mostRecent.daysBetween(dt)==1 ? run+1 : 1;
            result.longestStreak=Math.max(result.longestStreak,run);
            result.mostRecent=dt;
        }
        if(result.mostRecent!=null && result.mostRecent.daysBetween(asOf)<=1)result.currentStreak=run;
        if(result.eligible>0)result.percent=(100.0*result.logged/result.eligible).setScale(2);
        return result;
    }
}
