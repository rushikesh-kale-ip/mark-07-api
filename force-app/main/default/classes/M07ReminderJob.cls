public with sharing class M07ReminderJob implements Queueable,Database.AllowsCallouts {
    public static List<String> slots(String text){
        List<String> result=new List<String>();
        if(String.isBlank(text))return result;
        Integer pos=0;
        while(pos+6<=text.length()){
            String start=text.substring(pos,pos+6);
            if(!Pattern.matches('&&[0-9]{2}&&',start))break;
            Integer hour=Integer.valueOf(start.substring(2,4));
            if(hour>23||Math.mod(hour,3)!=0)break;
            String endMarker='&&'+hourText(Math.mod(hour+3,24))+'&&';
            Integer stop=text.indexOf(endMarker,pos+6);
            if(stop<0)break;
            if(!String.isBlank(text.substring(pos+6,stop)))result.add(hourText(hour));
            pos=stop+6;
        }
        return result;
    }
    private static String hourText(Integer h){return h<10?'0'+h:String.valueOf(h);}
    private static String clock(Integer h){return String.valueOf(Math.mod(h+11,12)+1)+(h<12?' AM':' PM');}
    public void execute(QueueableContext context){
        Datetime stamp=System.now();
        if(stamp.format('HH','Asia/Kolkata')=='09'){
            Id pid=M07Api.profile(false).Id;
            if(M07Studio.getSettings(pid).coach==true){
                try{M07Studio.generate(pid,Date.valueOf(stamp.format('yyyy-MM-dd','Asia/Kolkata')).addDays(-1));}
                catch(Exception e){System.debug(LoggingLevel.WARN,'MARK 07 coach unavailable: '+e.getTypeName());}
                System.enqueueJob(new M07Delivery());return;
            }
        }
        runAt(stamp);
    }
    public static void runAt(Datetime now){
        Id pid=M07Api.profile(false).Id;
        Mark07_Profile__c p=[SELECT Id,Push_Token__c,Push_Last_Slot__c FROM Mark07_Profile__c WHERE Id=:pid];
        M07Studio.Settings prefs=M07Studio.getSettings(pid);
        if(prefs.enabled!=null){
            if(prefs.enabled)M07Delivery.run(p,now,prefs);
            return;
        }
        Date today=now.date();
        Integer hour=now.hour();
        if(hour<9||hour>21)return;
        // The log uses calendar dates (including 00 and 03). Midnight ends yesterday's 21 slot.
        Integer endHour=(hour/3)*3;
        Integer startHour=Math.mod(endHour+21,24);
        Date logDay=endHour==0?today.addDays(-1):today;
        String slot=hourText(startHour),stamp=String.valueOf(logDay)+'-'+slot;
        Boolean sentLog=false;
        if(!String.isBlank(p.Push_Token__c) && p.Push_Last_Slot__c!=stamp){
            List<Mark07_Daily__c> days=[SELECT Time_Log__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c=:logDay LIMIT 1];
            if(days.isEmpty()||!slots(days[0].Time_Log__c).contains(slot)){
                sentLog=M07Notify.push(p.Push_Token__c,'Update your Daily Log','Record '+clock(startHour)+' – '+clock(endHour),
                    '/time-log?date='+String.valueOf(logDay)+'&slot='+slot,'log-'+stamp);
            }
        }
        // Start tomorrow's plan reminders at 9 AM; retry unsuccessful/overdue plans on later runs.
        Date cutoff=hour>=9?today.addDays(1):today;
        List<Mark07_Action__c> plans=[SELECT Id,Name,Due_Date__c,Settings_JSON__c,LastModifiedDate FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Plan' AND Due_Date__c<=:cutoff ORDER BY Due_Date__c LIMIT 8];
        Map<Id,Mark07_Action__c> changes=new Map<Id,Mark07_Action__c>();
        Set<Id> complete=new Set<Id>();
        for(Mark07_Action__c row:plans){
            Map<String,Object> state=new Map<String,Object>();
            if(!String.isBlank(row.Settings_JSON__c)){
                try{state=(Map<String,Object>)JSON.deserializeUntyped(row.Settings_JSON__c);}catch(Exception e){continue;}
                if(state==null)continue;
            }
            Boolean tg=state.get('telegram')==true, push=state.get('push')==true;
            Boolean notified=state.get('notified')==true;
            String msg=row.Name+' · '+String.valueOf(row.Due_Date__c);
            if(!tg)tg=M07Notify.telegram('MARK 07 plan: '+msg);
            if(!push)push=M07Notify.push(p.Push_Token__c,'Upcoming plan',msg,'/plans','plan-'+row.Id);
            if(tg&&push)complete.add(row.Id);
            changes.put(row.Id,new Mark07_Action__c(Id=row.Id,Settings_JSON__c=JSON.serialize(new Map<String,Object>{'telegram'=>tg,'push'=>push,'notified'=>notified})));
        }
        // All callouts precede DML. Recheck rows under lock: do not delete a concurrently edited plan.
        Mark07_Profile__c latest=[SELECT Id,Push_Token__c FROM Mark07_Profile__c WHERE Id=:pid FOR UPDATE];
        if(sentLog && latest.Push_Token__c==p.Push_Token__c)update new Mark07_Profile__c(Id=pid,Push_Last_Slot__c=stamp);
        if(changes.isEmpty())return;
        Map<Id,Mark07_Action__c> original=new Map<Id,Mark07_Action__c>(plans);
        Set<Id> ids=changes.keySet();
        List<Mark07_Action__c> updates=new List<Mark07_Action__c>(),removals=new List<Mark07_Action__c>(),notices=new List<Mark07_Action__c>();
        for(Mark07_Action__c row:[SELECT Id,Name,Due_Date__c,Settings_JSON__c,LastModifiedDate FROM Mark07_Action__c WHERE Id IN :ids AND Profile__c=:pid AND Type__c='Plan' FOR UPDATE]){
            Mark07_Action__c before=original.get(row.Id);
            if(row.LastModifiedDate!=before.LastModifiedDate||row.Name!=before.Name||row.Due_Date__c!=before.Due_Date__c||row.Settings_JSON__c!=before.Settings_JSON__c)continue;
            Map<String,Object> state=(Map<String,Object>)JSON.deserializeUntyped(changes.get(row.Id).Settings_JSON__c);
            if(state.get('notified')!=true){
                notices.add(new Mark07_Action__c(Profile__c=pid,Type__c='Notification',Name=row.Name,
                    Due_Date__c=row.Due_Date__c,Active__c=true,External_Key__c='notice-'+row.Id+'-'+row.LastModifiedDate.getTime()));
                state.put('notified',true);
            }
            String nextState=JSON.serialize(state);
            if(row.Settings_JSON__c!=nextState)updates.add(new Mark07_Action__c(Id=row.Id,Settings_JSON__c=nextState));
            if(complete.contains(row.Id))removals.add(row);
        }
        // Notice and delivery marker commit together. Read/delete is independent of external retries.
        if(!notices.isEmpty())insert notices;
        if(!updates.isEmpty())update updates;
        // If cleanup fails, accepted flags are retained and the next run does not resend.
        if(!removals.isEmpty())Database.delete(removals,false);
    }
}