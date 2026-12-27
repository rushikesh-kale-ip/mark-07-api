public with sharing class M07Insights {
    public class Notice {
        public String key,kind,subject,message;
        public Notice(Date dt,String category,String topic,String text){
            key=String.valueOf(dt)+'-'+topic+'-'+category;
            kind=category;subject=topic;message=text;
        }
    }
    private static Decimal change(List<Decimal> vals,Integer minimum){
        if(vals.size()<minimum)return null;
        Integer half=vals.size()/2;
        Decimal delta=0;
        for(Integer i=0;i<half;i++)delta+=vals[vals.size()-1-i]-vals[i];
        return delta/half;
    }
    public static List<Notice> evaluate(Map<Date,M07Engine.Result> history,Date asOf,M07Engine.Rules r,Set<String> seen){
        List<Notice> notices=new List<Notice>();
        List<String> topics=new List<String>{'HEALTH','MENTAL','CAREER','HAPPINESS','CREATIVITY','PERSONALITY','SPIRITUALITY','ECONOMIC','DISCIPLINE','CONTROL','MPDS','EXECUTION'};
        Map<String,List<Decimal>> series=new Map<String,List<Decimal>>();
        for(String topic:topics)series.put(topic,new List<Decimal>());
        Integer logged=0,heavy=0,balanced=0;
        List<Decimal> compareVals=new List<Decimal>(),moneyVals=new List<Decimal>();
        for(Integer offsetDay=-4;offsetDay<=0;offsetDay++){
            M07Engine.Result item=history.get(asOf.addDays(offsetDay));
            if(item==null || item.recorded!=true)continue;
            logged++;
            if(item.comparison!=null)compareVals.add(item.comparison);
            if(item.moneyStress!=null)moneyVals.add(item.moneyStress);
            if(item.scores.get('EXECUTION')>=r.overload && item.energy!=null && item.energy<=r.lowEnergy)heavy++;
            if(item.scores.get('EXECUTION')>=60 && item.scores.get('MENTAL')>=70 && item.energy>=3)balanced++;
            for(String topic:topics)if(item.scores.get(topic)!=null)series.get(topic).add(item.scores.get(topic));
        }
        if(logged<r.minimumDays)notices.add(new Notice(asOf,'Insufficient Data','TRACKING','Log more days to see a five-day trend.'));
        else{
            Map<String,Decimal> changes=new Map<String,Decimal>();
            for(String topic:topics){
                Decimal delta=change(series.get(topic),r.minimumDays);
                if(delta==null)continue;
                changes.put(topic,delta);
                String kind=delta>=r.trend ? 'Improvement' : (delta<=-r.trend?'Decline':'Stable');
                notices.add(new Notice(asOf,kind,topic,topic+' score change across recorded days: '+String.valueOf(delta.setScale(1))+' points.'));
            }
            if(logged<5)notices.add(new Notice(asOf,'Consistency','TRACKING','Some dates have no entries. Missing days were excluded from trends.'));
            if(heavy>=2)notices.add(new Notice(asOf,'Overclock','ENERGY','High activity coincided with low reported energy. Consider a lighter plan.'));
            if(changes.get('CAREER')>=r.trend && changes.get('HAPPINESS')<=-r.trend)
                notices.add(new Notice(asOf,'Suggestion','BALANCE','Career scores rose while happiness fell. What would make room for enjoyment?'));
            if(change(compareVals,r.minimumDays)>=1 && change(moneyVals,r.minimumDays)>=1)
                notices.add(new Notice(asOf,'Suggestion','COMPARISON','Comparison and money tension both rose. Revisit what is within your control.'));
            if(balanced>=r.minimumDays && heavy==0)notices.add(new Notice(asOf,'Stable','BALANCE','You reported steady activity, energy and mental balance on several days.'));
        }
        List<Notice> fresh=new List<Notice>();
        for(Notice n:notices)if(!seen.contains(n.key))fresh.add(n);
        return fresh;
    }
}
