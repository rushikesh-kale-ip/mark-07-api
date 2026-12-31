public with sharing class M07Backup {
    // Exports one small portable page per entity. IDs are replaced by external keys.
    // Restore is insert-only. Derived totals are rebuilt by the normal daily pipeline.
    public static Object run(Mark07_Profile__c p,String method,String action){
        if(method=='GET' && action=='export'){
            String entity=M07Api.param('entity');
            if(String.isBlank(entity))return new Map<String,Object>{'version'=>1,'profileKey'=>p.External_Key__c,'entities'=>new List<String>{'profile','config','phases','knowledge','tasks','daily','progress','rewards','actions'}};
            M07Api.require((M07Catalog.OBJECTS.containsKey(entity) || entity=='progress' || entity=='rewards') && entity!='skills','Unknown export entity');
            return new Map<String,Object>{'version'=>1,'profileKey'=>p.External_Key__c,'entity'=>entity,'page'=>M07Catalog.page(p,entity,M07Api.param('after'),5)};
        }
        M07Api.require(method=='POST' && new Set<String>{'validate','restore'}.contains(action),'Unknown backup operation');
        return restoreSources(p,action,M07Api.body());
    }
    public static Object restoreSources(Mark07_Profile__c p,String action,Map<String,Object> input){
        M07Api.require(M07Api.str(input.get('version'))=='1' && M07Api.str(input.get('profileKey'))==p.External_Key__c,'Backup version or owner mismatch');
        String entity=M07Api.str(input.get('entity'));
        M07Api.require(new Set<String>{'config','phases','knowledge','tasks','actions','daily'}.contains(entity),'Derived entities are audit-only; restore source entities');
        List<Object> records=(List<Object>)input.get('records');
        M07Api.require(records!=null && records.size()>0 && records.size()<=(entity=='daily'?1:5),'Restore one day or up to five source rows at a time');
        Savepoint previewPoint;
        if(action=='validate')previewPoint=Database.setSavepoint();
        Integer inserted=0,skipped=0;
        for(Object raw:records){
            Map<String,Object> record=(Map<String,Object>)raw;
            String k=M07Api.str(record.get('External_Key__c'));
            M07Api.require(!String.isBlank(k) && k.length()<=100,'Invalid external key');
            List<SObject> existing=M07Catalog.rows(p,entity,k,null,2);
            if(!existing.isEmpty()){
                M07Api.require(existing.size()==1,'Duplicate key');
                Map<String,Object> current=M07Catalog.view(existing[0],entity);
                for(String f:current.keySet())if(f!='key' && f!='name' && record.containsKey(f) && entity!='daily')M07Api.require(JSON.serialize(current.get(f))==JSON.serialize(record.get(f)),'Existing row differs; restore will not overwrite');
                if(entity=='daily')M07Api.require(JSON.serialize(current.get('Inputs_JSON__c'))==JSON.serialize(record.get('Inputs_JSON__c')) && JSON.serialize(current.get('Tasks_JSON__c'))==JSON.serialize(record.get('Tasks_JSON__c')) && JSON.serialize(current.get('Journal__c'))==JSON.serialize(record.get('Journal__c')) && JSON.serialize(current.get('Tags_JSON__c'))==JSON.serialize(record.get('Tags_JSON__c')),'Existing day differs; restore will not overwrite');
                skipped++;continue;
            }
            if(entity=='daily'){
                Date dt=M07Api.day(M07Api.str(record.get('Record_Date__c')));
                Id pid=p.Id;
                AggregateResult sums=[SELECT SUM(Daily_XP__c) total FROM Mark07_Daily__c WHERE Profile__c=:pid WITH USER_MODE];
                Decimal storedXP=(Decimal)sums.get('total');
                M07Api.require(M07Api.num(storedXP)==M07Api.num(p.Total_XP__c),'Restore requires a reconciled ledger; retained XP cannot be counted twice');
                M07Api.require(k==M07Api.key(p,'day-'+String.valueOf(dt)),'Daily key does not match date');
                Map<String,Object> dayInput=(Map<String,Object>)JSON.deserializeUntyped((String)record.get('Inputs_JSON__c'));
                dayInput.put('journal',record.get('Journal__c'));
                dayInput.put('tags',String.isBlank((String)record.get('Tags_JSON__c'))?new List<String>():JSON.deserializeUntyped((String)record.get('Tags_JSON__c')));
                List<M07Daily.DoneTask> taskArchive=String.isBlank((String)record.get('Tasks_JSON__c'))?new List<M07Daily.DoneTask>():(List<M07Daily.DoneTask>)JSON.deserialize((String)record.get('Tasks_JSON__c'),List<M07Daily.DoneTask>.class);
                Set<String> keys=new Set<String>();
                for(M07Daily.DoneTask item:taskArchive){M07Api.require(!String.isBlank(item.key) && !keys.contains(item.key) && item.completed!=null,'Invalid completed task archive');keys.add(item.key);}
                M07Engine.Context historical;
                if(!String.isBlank((String)record.get('Scores_JSON__c'))){
                    Map<String,Object> snap=(Map<String,Object>)JSON.deserializeUntyped((String)record.get('Scores_JSON__c'));
                    if(snap.get('historicalContext')!=null){
                        historical=(M07Engine.Context)JSON.deserialize(JSON.serialize(snap.get('historicalContext')),M07Engine.Context.class);
                        M07Engine.Context currentContext=M07Daily.context(p);
                        String rulesJSON=JSON.serialize(historical.rules);
                        M07Api.require(rulesJSON==JSON.serialize(currentContext.rules) || rulesJSON==JSON.serialize(M07Engine.defaults()),'Historical scoring rules differ; restore matching configuration first');
                        M07Api.require(historical.skills.size()<=50,'Historical skill limit');
                        for(String skillKey:historical.skills.keySet()){
                            SObject skillSetting=M07Catalog.find(p,'skills',skillKey);
                            M07Engine.Skill sk=historical.skills.get(skillKey);
                            M07Api.require(sk.category==(String)skillSetting.get('Category__c') && sk.targetMinutes>0 && sk.targetMinutes<=1440 && sk.priority>0 && sk.priority<=5,'Invalid historical skill');
                        }
                    }
                }
                M07Daily.persist(p,dt,dayInput,null,taskArchive,historical);
                Mark07_Daily__c saved=M07Daily.existing(p.Id,dt);
                if(record.get('phaseKey')!=null)saved.Phase__c=M07Catalog.find(p,'phases',(String)record.get('phaseKey')).Id;
                if(record.get('Insights_JSON__c')!=null){
                    M07Daily.Dismissed state=(M07Daily.Dismissed)JSON.deserialize((String)record.get('Insights_JSON__c'),M07Daily.Dismissed.class);
                    M07Api.require(state.seen!=null && state.seen.size()<=100,'Invalid dismissal archive');
                    saved.Insights_JSON__c=JSON.serialize(state);
                }
                update saved;
            }else{
                SObject row=Schema.getGlobalDescribe().get(M07Catalog.OBJECTS.get(entity)).newSObject();
                row.put('External_Key__c',k);row.put('Profile__c',p.Id);
                for(String fieldName:M07Catalog.FIELDS.get(entity).split(',')){
                    if(fieldName=='External_Key__c' || fieldName.contains('.') || !record.containsKey(fieldName))continue;
                    M07Catalog.assign(row,fieldName,record.get(fieldName));
                }
                if(entity=='phases'){
                    if(record.get('parentKey')!=null)row.put('Parent_Phase__c',M07Catalog.find(p,'phases',(String)record.get('parentKey')).Id);
                    M07Catalog.legacyPhase(row);
                }
                if(entity=='tasks' || entity=='knowledge'){
                    String skillKey=(String)row.get('Skill_Key__c');
                    if(!String.isBlank(skillKey))M07Catalog.find(p,'skills',skillKey);
                }
                if(entity=='tasks' && row.get('Type__c')==null)row.put('Type__c','Task');
                if(entity=='tasks')M07Api.require(new Set<String>{'Task','Long Term Task'}.contains((String)row.get('Type__c')),'Invalid task type');
                if(entity=='actions')M07Api.require(new Set<String>{'Goal','Problem','Learning Implementation'}.contains((String)row.get('Type__c')),'Invalid action type');
                Database.insert(row,AccessLevel.USER_MODE);
            }
            inserted++;
        }
        if(previewPoint!=null){Database.rollback(previewPoint);Database.releaseSavepoint(previewPoint);}
        return new Map<String,Object>{'valid'=>true,'applied'=>action=='restore','inserted'=>inserted,'skipped'=>skipped,'derivedRecomputed'=>entity=='daily'};
    }
}