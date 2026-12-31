// Advanced reminders run in a separate transaction after a Coach write.
public with sharing class M07Delivery implements Queueable,Database.AllowsCallouts {
    public void execute(QueueableContext ctx){M07ReminderJob.runAt(System.now());}
    public class Receipt {
        public String key,kind,day,push,telegram;
        public Integer attempts;
    }
    private class Notice {
        String kind,key,title,route,detail;
        Date due;
        Mark07_Action__c plan;
        Notice(String typeName,String suffix,String message,String path,Date dt){
            kind=typeName;key=kind+'-'+suffix;title=message;route=path;due=dt;
        }
    }
    private static List<Notice> collect(Mark07_Profile__c p,Date dt,Integer hour,M07Studio.Settings s){
        List<Notice> result=new List<Notice>();
        Id pid=p.Id;
        Date tomorrow=dt.addDays(1),yesterday=dt.addDays(-1);
        Boolean complete=false,hasReview=false;
        String stamp=String.valueOf(dt);
        for(Mark07_History__c h:[SELECT Record_Date__c,AI_Summary__c,Finalized__c,Achievements_JSON__c,Scores_JSON__c
            FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c IN (:dt,:yesterday) ORDER BY Record_Date__c]){
            if(h.Record_Date__c==yesterday && String.isNotBlank(h.AI_Summary__c)){
                Notice coach=new Notice('summary',stamp,'Your daily review is ready','/ai-summary',yesterday);
                coach.detail=h.AI_Summary__c;result.add(coach);
            }
            if(h.Record_Date__c==dt){
                complete=h.Finalized__c==true;
                if(String.isNotBlank(h.Scores_JSON__c)){
                    M07V2Engine.Result r=M07V2Store.resultOf(h);
                    hasReview=r.finalized!=null && r.finalized.get('reflection')==true;
                }
            }
            if(String.isNotBlank(h.Achievements_JSON__c)){
                for(Object raw:(List<Object>)JSON.deserializeUntyped(h.Achievements_JSON__c)){
                    String award=(String)M07V2Inputs.objectMap(raw).get('key');
                    result.add(new Notice('reward',award,('Unlocked · '+award.replace('_',' ')).left(80),'/rewards',h.Record_Date__c));
                }
            }
        }
        for(Mark07_Action__c row:[SELECT Id,Name,Due_Date__c,LastModifiedDate,Settings_JSON__c FROM Mark07_Action__c
            WHERE Profile__c=:pid AND Type__c='Plan' AND Due_Date__c<=:tomorrow ORDER BY Due_Date__c LIMIT 8]){
            Notice n=new Notice('plan',row.Id+'-'+row.LastModifiedDate.getTime(),row.Name,'/plans',row.Due_Date__c);
            n.plan=row;result.add(n);
        }
        if(Math.mod(hour-9,s.frequency)==0){
            Integer h=(hour/3)*3-3;
            String slot=h<10?'0'+h:String.valueOf(h);
            List<Mark07_Daily__c> work=[SELECT Time_Log__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c=:dt LIMIT 1];
            if(work.isEmpty()||!M07ReminderJob.slots(work[0].Time_Log__c).contains(slot))
                result.add(new Notice('log',stamp+'-'+slot,'Update your Daily Log','/time-log?date='+stamp+'&slot='+slot,dt));
        }
        if([SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c IN ('Task','Long Term Task')
            AND Priority__c='P1' AND (Due_Date__c=null OR Due_Date__c<=:dt) AND (Status__c=null OR Status__c='Open')]>0)
            result.add(new Notice('task',stamp,'Review your open P1 tasks','/tasks',dt));
        if(hour>=18 && !hasReview)result.add(new Notice('checkin',stamp,'Your evening reflection is still open','/today',dt));
        if(hour>=18 && !complete && p.Current_Streak__c>0)
            result.add(new Notice('streak',stamp,'Keep your streak going with a check-in','/today',dt));
        if(p.Rank__c!=null && p.Total_XP__c>0)result.add(new Notice('rank',p.Rank__c,'Current rank · '+p.Rank__c,'/rewards',dt));
        for(M07Studio.Goal g:s.goals){
            if(g.metric!='xp' && g.metric!='streak')continue;
            Decimal value=g.metric=='xp'?p.Total_XP__c:p.Current_Streak__c;
            if(value!=null && value<g.target && value*10>=g.target*9)
                result.add(new Notice('near',g.code+'-'+stamp,'Almost there · '+g.code.replace('_',' '),'/rewards',dt));
        }
        return result;
    }
    public static void run(Mark07_Profile__c device,Datetime now,M07Studio.Settings s){
        Integer hour=Integer.valueOf(now.format('HH','Asia/Kolkata'));
        if(hour<s.firstHour || hour>s.lastHour)return;
        Date dt=Date.valueOf(now.format('yyyy-MM-dd','Asia/Kolkata'));
        Id pid=device.Id;
        Mark07_Profile__c p=M07Api.profile(false);
        M07Api.require(p.Id==pid,'Profile changed');
        String raw=[SELECT Delivery_Log__c FROM Mark07_Profile__c WHERE Id=:pid].Delivery_Log__c;
        List<Receipt> recent=new List<Receipt>();
        Map<String,Receipt> byKey=new Map<String,Receipt>();
        Integer used=0;
        if(String.isNotBlank(raw)){
            for(Receipt item:(List<Receipt>)JSON.deserialize(raw,List<Receipt>.class)){
                if(Date.valueOf(item.day)<=dt.addDays(-s.retention))continue;
                recent.add(item);byKey.put(item.key,item);
                if(item.day==String.valueOf(dt))used++;
            }
        }
        List<Mark07_Action__c> inbox=new List<Mark07_Action__c>();
        Map<Id,Mark07_Action__c> finished=new Map<Id,Mark07_Action__c>();
        Integer sends=0;

        for(Notice n:collect(p,dt,hour,s)){
            String channel=s.channels.get(n.kind);
            if(channel==null || channel=='off')continue;
            Receipt receipt=byKey.get(n.key);
            Boolean fresh=receipt==null;
            if(fresh){
                if(used>=s.dailyCap || (n.kind=='reward' && n.due<dt && s.retention==1))continue;
                receipt=new Receipt();receipt.kind=n.kind;receipt.day=String.valueOf(dt);
                receipt.key=n.key;receipt.attempts=0;
                Boolean seen=false;
                if(n.plan!=null && String.isNotBlank(n.plan.Settings_JSON__c)){
                    Map<String,Object> flags=M07V2Inputs.objectMap(JSON.deserializeUntyped(n.plan.Settings_JSON__c));
                    if(flags.get('telegram')==true)receipt.telegram='ACCEPTED';
                    if(flags.get('push')==true)receipt.push='ACCEPTED';
                    seen=flags.get('notified')==true;
                }
                if(!seen)inbox.add(new Mark07_Action__c(Profile__c=pid,Type__c='Notification',Name=n.title.left(80),
                    Due_Date__c=n.due,Details__c=n.route,Active__c=true,External_Key__c='notice-'+EncodingUtil.convertToHex(Crypto.generateAesKey(128))));
                used++;
if (recent.isEmpty()) {
    recent.add(receipt);
} else {
    recent.add(0, receipt);
}
byKey.put(n.key, receipt);
            }
            Boolean push=channel=='push'||channel=='both',telegram=channel=='telegram'||channel=='both';
            if(!fresh && (receipt.attempts>=3 || ((!push || receipt.push=='ACCEPTED') && (!telegram || receipt.telegram=='ACCEPTED'))))continue;
            receipt.attempts++;
            String message=s.privateMode==false?n.title+' · '+String.valueOf(n.due):'Open MARK 07 for your update.';
            if(push && receipt.push!='ACCEPTED')receipt.push=M07Notify.pushStatus(device.Push_Token__c,'MARK 07',message,n.route,n.key);
            if(telegram && receipt.telegram!='ACCEPTED')
                receipt.telegram=M07Notify.telegram(s.privateMode==false && n.detail!=null?n.detail:message)?'ACCEPTED':'FAILED';
            if(n.plan!=null && (!push || receipt.push=='ACCEPTED') && (!telegram || receipt.telegram=='ACCEPTED'))finished.put(n.plan.Id,n.plan);
            sends++;
            if(sends>=6)break;
        }
        while(recent.size()>90)recent.remove(recent.size()-1);
        String nextLog=JSON.serialize(recent,true);
        if(nextLog==raw && sends==0 && hour!=s.firstHour)return;
        Mark07_Profile__c locked=[SELECT Id,Delivery_Log__c FROM Mark07_Profile__c WHERE Id=:pid FOR UPDATE];
        M07Api.require(locked.Delivery_Log__c==raw,'Another run updated reminders');
        locked.Delivery_Log__c=nextLog;update locked;
        insert inbox;
        if(!finished.isEmpty()){
            Set<Id> ids=finished.keySet();
            List<Mark07_Action__c> removeRows=new List<Mark07_Action__c>();
            for(Mark07_Action__c row:[SELECT Id,LastModifiedDate,Name,Due_Date__c FROM Mark07_Action__c WHERE Id IN :ids AND Profile__c=:pid AND Type__c='Plan' FOR UPDATE]){
                Mark07_Action__c original=finished.get(row.Id);
                if(original.LastModifiedDate==row.LastModifiedDate && original.Name==row.Name && original.Due_Date__c==row.Due_Date__c)removeRows.add(row);
            }
            delete removeRows;
        }
        Datetime expiry=now.addDays(-s.retention);
        delete [SELECT Id FROM Mark07_Action__c WHERE Type__c='Notification' AND Profile__c=:pid AND CreatedDate<:expiry LIMIT 100];
    }
}
