// A one-way projection. Never serialize an SObject or a complete History JSON document into a prompt.
public with sharing class M07CoachFacts {
    public class FactsException extends Exception {}
    public Date day { get; private set; }
    public Boolean sample { get; private set; }
    public Map<String,Decimal> current { get; private set; }
    public Map<String,Decimal> priorMean { get; private set; }
    public Map<String,Integer> priorCount { get; private set; }
    public Decimal dailyXP { get; private set; }
    private M07CoachFacts() {}

    public static List<String> metrics(){
        return new List<String>{'health','career','wellness','mental','control'};
    }
    private class Snapshot {
        public Map<String,Decimal> scores;
        public Map<String,Boolean> finalized;
    }
    @TestVisible private static Map<String,Decimal> project(String raw){
        Map<String,Decimal> safe = new Map<String,Decimal>();
        if(String.isBlank(raw)) return safe;
        Snapshot s;
        try {
            s = (Snapshot)JSON.deserialize(raw,Snapshot.class);
        } catch(Exception e){
            throw new FactsException('M07_SCORE_FORMAT: unsupported score document.');
        }
        if(s==null || s.scores==null || s.finalized==null) return safe;
        for(String metric:metrics()){
            String section = metric=='control' ? 'reflection' : metric;
            Decimal val = s.scores.get(metric);
            if(s.finalized.get(section)==true && val!=null && val>=0 && val<=100){
                safe.put(metric,val.setScale(2,RoundingMode.HALF_UP));
            }
        }
        return safe;
    }

    @TestVisible private static M07CoachFacts summarize(Date reportDay, Decimal xpValue,
        Map<Date,Map<String,Decimal>> days, Boolean demo){
        M07CoachFacts facts = new M07CoachFacts();
        facts.day = reportDay;
        facts.sample = demo;
        facts.dailyXP = xpValue!=null && xpValue>=0 && xpValue<=100 ? xpValue : null;
        facts.current = days.get(reportDay);
        if(facts.current==null || facts.current.isEmpty()){
            throw new FactsException('M07_NO_SCORES: no finalized review categories for this date.');
        }
        facts.priorMean = new Map<String,Decimal>();
        facts.priorCount = new Map<String,Integer>();
        for(String metric:facts.current.keySet()){
            Decimal total = 0;
            Integer n = 0;
            for(Integer i=1;i<=6;i++){
                Map<String,Decimal> previous = days.get(reportDay.addDays(-i));
                if(previous!=null && previous.get(metric)!=null){
                    total += previous.get(metric);
                    n++;
                }
            }
            facts.priorCount.put(metric,n);
            if(n>=3) facts.priorMean.put(metric,(total/n).setScale(2,RoundingMode.HALF_UP));
        }
        return facts;
    }

    public static M07CoachFacts example(){
        Date d = Date.today();
        return summarize(d,55,new Map<Date,Map<String,Decimal>>{
            d => new Map<String,Decimal>{'health'=>84,'career'=>62,'wellness'=>75,'control'=>80},
            d.addDays(-1) => new Map<String,Decimal>{'health'=>72,'career'=>71},
            d.addDays(-2) => new Map<String,Decimal>{'health'=>74,'career'=>67,'wellness'=>73},
            d.addDays(-4) => new Map<String,Decimal>{'health'=>76,'career'=>72}
        },true);
    }

    // Optional, explicit live mode only. Dynamic SOQL keeps the test package self-contained.
    public static M07CoachFacts forDay(Date d){
        if(d==null || d>Date.today()) throw new FactsException('M07_DATE: use a recorded day.');
        List<SObject> profiles = Database.queryWithBinds(
            'SELECT Id FROM Mark07_Profile__c WHERE Active__c=true AND User__c=:actor LIMIT 2',
            new Map<String,Object>{'actor'=>UserInfo.getUserId()}, AccessLevel.USER_MODE);
        if(profiles.size()!=1) throw new FactsException('M07_PROFILE: expected one accessible active profile.');
        List<SObject> history = Database.queryWithBinds(
            'SELECT Record_Date__c, Daily_XP__c, Scores_JSON__c FROM Mark07_History__c '+
            'WHERE Profile__c=:pid AND Record_Date__c>=:firstDay AND Record_Date__c<=:lastDay LIMIT 8',
            new Map<String,Object>{'pid'=>profiles[0].Id,'firstDay'=>d.addDays(-6),'lastDay'=>d}, AccessLevel.USER_MODE);
        Map<Date,Map<String,Decimal>> days = new Map<Date,Map<String,Decimal>>();
        Decimal xpValue;
        for(SObject row:history){
            Date dt = (Date)row.get('Record_Date__c');
            if(days.containsKey(dt)) throw new FactsException('M07_DUPLICATE: duplicate History day.');
            days.put(dt,project((String)row.get('Scores_JSON__c')));
            if(dt==d) xpValue=(Decimal)row.get('Daily_XP__c');
        }
        return summarize(d,xpValue,days,false);
    }

    public String prompt(){
        return 'MARK07_REVIEW\nUse the MARK 07 article. Reply with three lines starting KEEP=, NOTICE= and NEXT=. '+
            'Only compare metrics that have a priorMean. No numbers or links in the response.\n'+
            JSON.serialize(new Map<String,Object>{'day'=>day,'sample'=>sample,'current'=>current,'dailyXP'=>dailyXP,
                'priorMean'=>priorMean,'priorCount'=>priorCount});
    }
}