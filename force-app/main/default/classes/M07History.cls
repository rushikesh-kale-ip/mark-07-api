public with sharing class M07History {
    public static Object read(Mark07_Profile__c p,String module){
        if(module=='rewards')return M07Catalog.page(p,'rewards',M07Api.param('after'),25);
        Date finish=String.isBlank(M07Api.param('to'))?Date.today():M07Api.day(M07Api.param('to'));
        Date start=String.isBlank(M07Api.param('from'))?finish.addDays(-29):M07Api.day(M07Api.param('from'));
        M07Api.require(start<=finish && start.daysBetween(finish)<=365 && finish<=Date.today(),'Date range must be at most 366 past or current dates');
        Id pid=p.Id;
        List<Object> points=new List<Object>();
        for(Mark07_Daily__c row:[SELECT Record_Date__c,Life_Score__c,Health_Score__c,Career_Score__c,Happiness_Score__c,Mental_Score__c,Creativity_Score__c,Execution_Score__c,Consistency_Score__c,Daily_XP__c
            FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c>=:start AND Record_Date__c<=:finish WITH USER_MODE ORDER BY Record_Date__c LIMIT 367]){
            points.add(new Map<String,Object>{'date'=>row.Record_Date__c,'life'=>row.Life_Score__c,'health'=>row.Health_Score__c,'career'=>row.Career_Score__c,'happiness'=>row.Happiness_Score__c,'mental'=>row.Mental_Score__c,'creativity'=>row.Creativity_Score__c,'execution'=>row.Execution_Score__c,'consistency'=>row.Consistency_Score__c,'xp'=>row.Daily_XP__c});
        }
        Map<String,Object> result=new Map<String,Object>{'from'=>start,'to'=>finish,'days'=>points};
        if(module=='progress'){
            result.put('progression',M07Catalog.page(p,'progress',M07Api.param('after'),50));
            result.put('standing',M07Rank.calculate(M07Api.num(p.Total_XP__c),M07Daily.context(p).rules));
            // Read long snapshots in a separate bounded window to support individual metric charts.
            String subject=M07Api.param('subject');
            if(!String.isBlank(subject)){
                M07Api.require(start.daysBetween(finish)<=30,'Individual series max 31 days');
                List<Object> series=new List<Object>();
                for(Mark07_Daily__c row:[SELECT Record_Date__c,Scores_JSON__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c>=:start AND Record_Date__c<=:finish WITH USER_MODE ORDER BY Record_Date__c LIMIT 32]){
                    if(String.isBlank(row.Scores_JSON__c))continue;
                    M07Engine.Result snap=(M07Engine.Result)JSON.deserialize(row.Scores_JSON__c,M07Engine.Result.class);
                    series.add(new Map<String,Object>{'date'=>row.Record_Date__c,'score'=>snap.scores.get(subject),'skillXP'=>snap.skillXP.get(subject),'minutes'=>snap.practice.get(subject)});
                }
                result.put('series',series);
            }
        }
        return result;
    }
}
