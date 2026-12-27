@RestResource(urlMapping='/mark07/v1/dashboard')
global with sharing class M07DashboardApi {
    private class DashboardCapacityException extends Exception {}
    private class DataConflictException extends Exception {}
    private static void send(Integer code, Object data) {
        RestContext.response.statusCode=code;
        RestContext.response.responseBody=Blob.valueOf(JSON.serialize(data,false));
    }
    private static void fail(Integer code,String errorKey){
        send(code,new Map<String,Object>{'ok'=>false,'error'=>errorKey});
    }
    @HttpGet
    global static void getDashboard(){
        RestContext.response.addHeader('Content-Type','application/json; charset=UTF-8');
        RestContext.response.addHeader('Cache-Control','private, no-store');
        try {
            Id actorId=UserInfo.getUserId();
            List<Mark07_Profile__c> profiles=[
                SELECT Id,External_Key__c,Display_Name__c,Total_XP__c,Current_Streak__c
                FROM Mark07_Profile__c WHERE User__c=:actorId AND Active__c=true
                WITH USER_MODE LIMIT 2];
            if(profiles.isEmpty()){fail(404,'PROFILE_MISSING');return;}
            if(profiles.size()!=1){fail(409,'AMBIGUOUS_PROFILE');return;}
            send(200,new Map<String,Object>{'ok'=>true,'data'=>assemble(profiles[0],Date.today())});
        } catch(QueryException problem){fail(403,'CHECK_READ_ACCESS');}
          catch(DashboardCapacityException problem){fail(409,'CONFIG_LIMIT');}
          catch(DataConflictException problem){fail(409,'DUPLICATE_DATA');}
          catch(JSONException problem){fail(500,'INVALID_STORED_JSON');}
          catch(Exception problem){fail(500,'DASHBOARD_LOAD_FAILED');}
    }
    private static Map<String,Object> assemble(Mark07_Profile__c profileRow,Date localDay){
        Id pid=profileRow.Id;
        Map<String,Object> data=new Map<String,Object>{
            'date'=>localDay,'timeZone'=>UserInfo.getTimeZone().getID(),
            'profile'=>new Map<String,Object>{'displayName'=>profileRow.Display_Name__c,
                'currentStreak'=>profileRow.Current_Streak__c}
        };
        List<Mark07_Phase__c> phases=[SELECT Name,Start_Date__c,End_Date__c,Parent_Phase__c,External_Key__c
            FROM Mark07_Phase__c WHERE Profile__c=:pid AND Status__c='Active'
            AND Start_Date__c<=:localDay AND (End_Date__c=null OR End_Date__c>=:localDay)
            WITH USER_MODE ORDER BY Start_Date__c DESC,External_Key__c ASC LIMIT 20];
        Mark07_Phase__c chosen;
        for(Mark07_Phase__c phaseRow:phases){
            if(chosen==null)chosen=phaseRow;
            if(phaseRow.Parent_Phase__c!=null){chosen=phaseRow;break;}
        }
        data.put('phase',chosen==null ? null : new Map<String,Object>{'name'=>chosen.Name,
            'key'=>chosen.External_Key__c,'startDate'=>chosen.Start_Date__c,'endDate'=>chosen.End_Date__c});
        List<Mark07_Config__c> cfg=[SELECT Name,External_Key__c,Active__c,Type__c,Skill_Status__c,Category__c,Settings_JSON__c
            FROM Mark07_Config__c WHERE Profile__c=:pid AND Active__c=true AND
            Type__c IN ('Skill','Reflection Tag','Score Rule','Rank Threshold','XP Rule')
            WITH USER_MODE ORDER BY Display_Order__c,Name,External_Key__c LIMIT 201];
        if(cfg.size()>200)throw new DashboardCapacityException('Too many configuration records');
        M07Engine.Context ctx=M07Engine.load(profileRow.External_Key__c,cfg);
        Integer xp=profileRow.Total_XP__c==null?0:profileRow.Total_XP__c.intValue();
        data.put('progression',M07Rank.calculate(xp,ctx.rules));
        data.put('rulesSource',ctx.source);
        List<Object> tags=new List<Object>();
        Set<String> subjects=new Set<String>();
        List<String> categories=new List<String>{'HEALTH','MENTAL','CAREER','CREATIVITY','PERSONALITY','SPIRITUALITY'};
        subjects.addAll(categories);
        subjects.addAll(ctx.skills.keySet());
        Map<String,Mark07_Progression__c> totals=new Map<String,Mark07_Progression__c>();
        for(Mark07_Progression__c prog:[SELECT Scope__c,Subject_Key__c,Total_XP__c,Level__c,Mastery__c,Practice_Minutes__c
                FROM Mark07_Progression__c WHERE Profile__c=:pid AND Subject_Key__c IN :subjects WITH USER_MODE]){
            String k=prog.Scope__c+'|'+prog.Subject_Key__c;
            if(totals.containsKey(k))throw new DataConflictException('Duplicate progression');
            totals.put(k,prog);
        }
        Map<String,Decimal> scores=addDaily(data,pid,localDay,ctx.rules);
        List<Object> development=new List<Object>(),skills=new List<Object>();
        for(String category:categories){
            Map<String,Object> tile=progressRow(category,totals.get('Category|'+category));
            tile.put('score',scores.get(category));development.add(tile);
        }
        for(Mark07_Config__c setting:cfg){
            String key=setting.External_Key__c;
            if(setting.Type__c=='Reflection Tag')tags.add(new Map<String,String>{'key'=>key,'label'=>setting.Name});
            if(setting.Type__c=='Skill' && ctx.skills.containsKey(key)){
                Map<String,Object> tile=progressRow(key,totals.get('Skill|'+key));
                tile.put('name',setting.Name);tile.put('category',setting.Category__c);
                tile.put('targetMinutes',ctx.skills.get(key).targetMinutes);
                skills.add(tile);
            }
        }
        data.put('characterDevelopment',development);data.put('activeSkills',skills);data.put('reflectionTags',tags);
        List<Object> lines=new List<Object>();
        Integer chars=0;
        Boolean more=false;
        for(Mark07_Knowledge__c row:[SELECT External_Key__c,Content__c FROM Mark07_Knowledge__c
            WHERE Profile__c=:pid AND Active__c=true AND Type__c='Affirmation'
            WITH USER_MODE ORDER BY External_Key__c LIMIT 51]){
            if(String.isBlank(row.Content__c))continue;
            chars+=row.Content__c.length();
            if(chars>60000 || lines.size()==50){more=true;break;}
            lines.add(new Map<String,String>{'key'=>row.External_Key__c,'text'=>row.Content__c});
        }
        data.put('affirmations',lines);data.put('moreAffirmations',more);
        List<Object> tasks=new List<Object>();data.put('moreTasks',false);
        for(Mark07_Task__c taskRow:[SELECT External_Key__c,Name,Priority__c,Status__c,Due_Date__c,Obstacle__c
            FROM Mark07_Task__c WHERE Profile__c=:pid AND Status__c IN ('Open','In Progress','Blocked')
            WITH USER_MODE ORDER BY Priority__c ASC,Due_Date__c ASC NULLS LAST,CreatedDate ASC,Id ASC LIMIT 26]){
            if(tasks.size()==25){data.put('moreTasks',true);break;}
            tasks.add(new Map<String,Object>{'key'=>taskRow.External_Key__c,'name'=>taskRow.Name,
                'priority'=>taskRow.Priority__c,'status'=>taskRow.Status__c,'dueDate'=>taskRow.Due_Date__c,'obstacle'=>taskRow.Obstacle__c});
        }
        data.put('tasks',tasks);
        List<Object> permanentTasks=new List<Object>();
        for(Mark07_Config__c taskConfig:[SELECT Name,External_Key__c FROM Mark07_Config__c WHERE Profile__c=:pid AND Active__c=true AND Type__c='Daily Task' WITH USER_MODE ORDER BY Display_Order__c LIMIT 100])
            permanentTasks.add(new Map<String,Object>{'key'=>taskConfig.External_Key__c,'name'=>taskConfig.Name,'type'=>'Permanent'});
        data.put('permanentTasks',permanentTasks);
        List<Mark07_Achievement__c> awards=[SELECT Name,Rule_Key__c,Unlocked_At__c FROM Mark07_Achievement__c WHERE Profile__c=:pid WITH USER_MODE ORDER BY Unlocked_At__c DESC LIMIT 1];
        data.put('recentAchievement',awards.isEmpty()?null:new Map<String,Object>{'name'=>awards[0].Name,'key'=>awards[0].Rule_Key__c,'unlockedAt'=>awards[0].Unlocked_At__c});
        List<Mark07_Notification__c> notices=[SELECT External_Key__c,Title__c,Message__c,Type__c FROM Mark07_Notification__c WHERE Profile__c=:pid WITH USER_MODE ORDER BY Occurred_At__c DESC LIMIT 1];
        data.put('recentNotification',notices.isEmpty()?null:new Map<String,Object>{'key'=>notices[0].External_Key__c,'title'=>notices[0].Title__c,'message'=>notices[0].Message__c,'type'=>notices[0].Type__c});
        data.put('unreadCount',[SELECT COUNT() FROM Mark07_Notification__c WHERE Profile__c=:pid WITH USER_MODE]);
        return data;
    }
    private static Map<String,Object> progressRow(String key,Mark07_Progression__c row){
        return new Map<String,Object>{'key'=>key,'xp'=>row==null?0:row.Total_XP__c,
            'level'=>row==null?1:row.Level__c,'mastery'=>row==null?null:row.Mastery__c,
            'practiceMinutes'=>row==null?0:row.Practice_Minutes__c};
    }
    private static Map<String,Decimal> addDaily(Map<String,Object> data,Id pid,Date localDay,M07Engine.Rules rules){
        Date first=localDay.addDays(-4);
        Map<Date,M07Engine.Result> history=new Map<Date,M07Engine.Result>();
        Map<String,Decimal> scores=new Map<String,Decimal>();
        Set<String> seen=new Set<String>();
        String feeling,journal;
        List<String> selectedTags=new List<String>();
        Decimal consistency,dailyXP;
        Integer anxiety;
        for(Mark07_Daily__c row:[SELECT Record_Date__c,Inputs_JSON__c,Scores_JSON__c,Journal__c,Tags_JSON__c,
            Insights_JSON__c,Life_Score__c,Happiness_Score__c,Execution_Score__c,Consistency_Score__c,Daily_XP__c,
            Health_Score__c,Mental_Score__c,Career_Score__c,Creativity_Score__c
            FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c>=:first AND Record_Date__c<=:localDay
            WITH USER_MODE ORDER BY Record_Date__c DESC LIMIT 6]){
            if(history.containsKey(row.Record_Date__c))throw new DataConflictException('Duplicate date');
            M07Engine.Result snapshot=new M07Engine.Result();
            if(!String.isBlank(row.Scores_JSON__c))snapshot=(M07Engine.Result)JSON.deserialize(row.Scores_JSON__c,M07Engine.Result.class);
            if(snapshot.scores==null)snapshot.scores=new Map<String,Decimal>();
            Map<String,Decimal> sc=snapshot.scores;
            if(row.Life_Score__c!=null)sc.put('LIFE',row.Life_Score__c);
            if(row.Happiness_Score__c!=null)sc.put('HAPPINESS',row.Happiness_Score__c);
            if(row.Execution_Score__c!=null)sc.put('EXECUTION',row.Execution_Score__c);
            if(row.Health_Score__c!=null)sc.put('HEALTH',row.Health_Score__c);
            if(row.Mental_Score__c!=null)sc.put('MENTAL',row.Mental_Score__c);
            if(row.Career_Score__c!=null)sc.put('CAREER',row.Career_Score__c);
            if(row.Creativity_Score__c!=null)sc.put('CREATIVITY',row.Creativity_Score__c);
            snapshot.day=row.Record_Date__c;
            if(!sc.isEmpty() && String.isBlank(row.Scores_JSON__c))snapshot.recorded=true;
            history.put(snapshot.day,snapshot);
            if(snapshot.day!=localDay)continue;
            scores=sc;consistency=row.Consistency_Score__c;dailyXP=row.Daily_XP__c;
            journal=row.Journal__c;
            if(!String.isBlank(row.Inputs_JSON__c)){
                DashboardInputs inputs=(DashboardInputs)JSON.deserialize(row.Inputs_JSON__c,DashboardInputs.class);
                feeling=inputs.feeling;
                if(inputs.ratings!=null)anxiety=inputs.ratings.get('anxiety');
            }
            if(!String.isBlank(row.Tags_JSON__c))selectedTags=(List<String>)JSON.deserialize(row.Tags_JSON__c,List<String>.class);
            if(!String.isBlank(row.Insights_JSON__c)){
                Dismissals state=(Dismissals)JSON.deserialize(row.Insights_JSON__c,Dismissals.class);
                if(state.seen!=null)seen.addAll(state.seen);
            }
        }
        data.put('hasDailyRecord',history.containsKey(localDay));
        data.put('lifeScores',new Map<String,Object>{'life'=>scores.get('LIFE'),'happiness'=>scores.get('HAPPINESS'),
            'anxiety'=>anxiety,'selfControl'=>scores.get('CONTROL'),'economic'=>scores.get('ECONOMIC'),'execution'=>scores.get('EXECUTION'),
            'consistency'=>consistency,'dailyXP'=>dailyXP});
        data.put('reflection',new Map<String,Object>{'feeling'=>feeling,'journal'=>journal,'tags'=>selectedTags});
        data.put('insights',M07Insights.evaluate(history,localDay,rules,seen));
        return scores;
    }
    private class DashboardInputs { public String feeling; public Map<String,Integer> ratings; }
    private class Dismissals { public List<String> seen; }
}
