public with sharing class M07Catalog {
    public static final Map<String,String> OBJECTS=new Map<String,String>{
        'plans'=>'Mark07_Action__c','actions'=>'Mark07_Action__c','tasks'=>'Mark07_Action__c','skills'=>'Mark07_Action__c','config'=>'Mark07_Action__c','knowledge'=>'Mark07_Knowledge__c',
        'phases'=>'Mark07_Phase__c','profile'=>'Mark07_Profile__c',
        'daily'=>'Mark07_Daily__c'};
    public static final Map<String,String> FIELDS=new Map<String,String>{
        'plans'=>'Name,External_Key__c,Due_Date__c',
        'actions'=>'Name,External_Key__c,Type__c,Details__c,Due_Date__c,Obstacle__c,Priority__c,Skill_Key__c,Status__c,Active__c',
        'tasks'=>'Name,Type__c,External_Key__c,Details__c,Due_Date__c,Obstacle__c,Priority__c,Skill_Key__c,Status__c',
        'skills'=>'Name,External_Key__c,Active__c,Category__c,Display_Order__c,Input_Type__c,Settings_JSON__c,Skill_Status__c,Type__c',
        'config'=>'Name,External_Key__c,Active__c,Category__c,Display_Order__c,Input_Type__c,Settings_JSON__c,Skill_Status__c,Type__c',
        'knowledge'=>'Name,External_Key__c,Active__c,Content__c,Skill_Key__c,Source_URL__c,Tags_JSON__c,Type__c',
        'phases'=>'Name,External_Key__c,Description__c,End_Date__c,Experience__c,Learning__c,Month_Only__c,Parent_Phase__r.External_Key__c,Start_Date__c,Status__c',
        'profile'=>'Name,External_Key__c,Display_Name__c,Journey_Start_Date__c,Total_XP__c,Current_Streak__c,Longest_Streak__c,Last_Recorded_Date__c,Rank__c,Level__c',
        'daily'=>'External_Key__c,Record_Date__c,Phase__r.External_Key__c,Inputs_JSON__c,Tasks_JSON__c,Journal__c,Tags_JSON__c,Insights_JSON__c,Scores_JSON__c,Daily_XP__c,Life_Score__c,Health_Score__c,Career_Score__c,Mental_Score__c,Happiness_Score__c,Creativity_Score__c,Execution_Score__c,Consistency_Score__c',
        'progress'=>'Name,External_Key__c,Scope__c,Subject_Key__c,Total_XP__c,Practice_Minutes__c,Level__c,Mastery__c,Last_Practiced__c',
        'rewards'=>'Name,External_Key__c,Rule_Key__c,Reward_XP__c,Unlocked_At__c,Evidence_JSON__c'};
    private static final Map<String,String> EDITS=new Map<String,String>{
        'plans'=>'Name,Due_Date__c',
        'actions'=>'Name,Type__c,Details__c,Due_Date__c,Status__c,Active__c',
        'tasks'=>'Name,Type__c,Details__c,Due_Date__c,Obstacle__c,Priority__c,Skill_Key__c,Status__c',
        'skills'=>'Name,Active__c,Category__c,Display_Order__c,Settings_JSON__c,Skill_Status__c',
        'config'=>'Name,Active__c,Display_Order__c,Settings_JSON__c',
        'knowledge'=>'Name,Active__c,Content__c,Skill_Key__c,Source_URL__c,Tags_JSON__c,Type__c',
        'phases'=>'Name,Description__c,End_Date__c,Experience__c,Learning__c,Month_Only__c,Start_Date__c,Status__c',
        'profile'=>'Display_Name__c'};
    public static List<SObject> rows(Mark07_Profile__c p,String module,String k,String afterKey,Integer maxRows){
        M07Api.require(OBJECTS.containsKey(module),'Unknown entity');
        Id pid=p.Id;
        String sql='SELECT Id,'+FIELDS.get(module)+(module=='tasks'?',CreatedDate':'')+' FROM '+OBJECTS.get(module)+' WHERE '+(module=='profile'?'Id':'Profile__c')+' = :pid';
        if(module=='plans')sql+=' AND Type__c = \'Plan\'';
        if(module=='tasks')sql+=' AND Type__c IN (\'Task\',\'Long Term Task\')';
        if(module=='actions')sql+=' AND Type__c IN (\'Goal\',\'Problem\',\'Learning Implementation\')';
        if(module=='config')sql+=' AND Type__c NOT IN (\'Task\',\'Long Term Task\',\'Goal\',\'Problem\',\'Learning Implementation\',\'Plan\',\'Notification\')';
        if(module=='skills')sql+=' AND Type__c = \'Skill\'';
        if(k!=null)sql+=' AND External_Key__c = :k';
        if(afterKey!=null)sql+=' AND External_Key__c > :afterKey';
        sql+=' ORDER BY External_Key__c LIMIT :maxRows';
        return Database.queryWithBinds(sql,new Map<String,Object>{'pid'=>pid,'k'=>k,'afterKey'=>afterKey,'maxRows'=>maxRows},AccessLevel.USER_MODE);
    }
    public static SObject find(Mark07_Profile__c p,String module,String k){
        List<SObject> found=rows(p,module,k,null,2);
        M07Api.require(found.size()==1,'Record not found or ambiguous');
        return found[0];
    }
    public static Map<String,Object> view(SObject row,String module){
        Map<String,Object> data=new Map<String,Object>();
        for(String f:FIELDS.get(module).split(',')){
            if(f.contains('.')){
                String rel=f.substringBefore('.');
                SObject parent=row.getSObject(rel);
                data.put(rel=='Parent_Phase__r'?'parentKey':'phaseKey',parent==null?null:parent.get('External_Key__c'));
            }else data.put(f,row.get(f));
        }
        if(module=='tasks' && row.getPopulatedFieldsAsMap().containsKey('CreatedDate'))data.put('CreatedDate',row.get('CreatedDate'));
        data.put('key',row.get('External_Key__c'));
        if(data.containsKey('Name'))data.put('name',data.get('Name'));
        return data;
    }
    public static Object page(Mark07_Profile__c p,String module,String afterKey,Integer size){
        if(module=='progress'||module=='rewards')return M07Lifetime.page(p.Id,module,afterKey,size);
        List<SObject> found=rows(p,module,null,afterKey,size+1);
        List<Object> items=new List<Object>();String nextKey;
        for(SObject row:found){if(items.size()==size)break;items.add(view(row,module));nextKey=(String)row.get('External_Key__c');}
        return new Map<String,Object>{'items'=>items,'nextCursor'=>found.size()>size?nextKey:null};
    }
    private static Object phasePage(Mark07_Profile__c p,String afterKey){
        Id pid=p.Id;Date cursorDate;
        if(afterKey!=null)cursorDate=(Date)find(p,'phases',afterKey).get('Start_Date__c');
        String sql='SELECT Id,'+FIELDS.get('phases')+' FROM Mark07_Phase__c WHERE Profile__c=:pid';
        if(cursorDate!=null)sql+=' AND (Start_Date__c < :cursorDate OR (Start_Date__c = :cursorDate AND External_Key__c > :afterKey))';
        sql+=' ORDER BY Start_Date__c DESC,External_Key__c ASC LIMIT 26';
        List<SObject> found=Database.queryWithBinds(sql,new Map<String,Object>{'pid'=>pid,'cursorDate'=>cursorDate,'afterKey'=>afterKey},AccessLevel.USER_MODE);
        List<Object> items=new List<Object>();String nextKey;
        for(SObject row:found){if(items.size()==25)break;items.add(view(row,'phases'));nextKey=(String)row.get('External_Key__c');}
        return new Map<String,Object>{'items'=>items,'nextCursor'=>found.size()>25?nextKey:null};
    }
    public static Object run(Mark07_Profile__c p,String module,String method,String k){
        M07Api.require(OBJECTS.containsKey(module),'Unknown module');
        if(method=='GET'){
            if(module=='profile')return view(find(p,module,p.External_Key__c),module);
            if(k!=null)return view(find(p,module,k),module);
            if(module=='phases')return phasePage(p,M07Api.param('after'));
            return page(p,module,M07Api.param('after'),25);
        }
        if(method=='DELETE'){
            M07Api.require(k!=null && new Set<String>{'tasks','actions','knowledge','plans'}.contains(module),'Deletion not supported');
            Database.delete(find(p,module,k),AccessLevel.USER_MODE);
            return new Map<String,Object>{'deleted'=>k};
        }
        Boolean createRow=method=='POST';
        M07Api.require(EDITS.containsKey(module) && (createRow || method=='PATCH'),'Unsupported method');
        M07Api.require(!createRow || (k==null && new Set<String>{'tasks','actions','skills','knowledge','phases','plans'}.contains(module)),'Creation not supported');
        M07Api.require(createRow || k!=null || module=='profile','Key required');
        Map<String,Object> input=M07Api.body();
        SObject row=createRow?Schema.getGlobalDescribe().get(OBJECTS.get(module)).newSObject():find(p,module,module=='profile'?p.External_Key__c:k);
        if(createRow){
            row.put('Profile__c',p.Id);row.put('External_Key__c',M07Api.newKey(p,module));
            if(module=='plans'){row.put('Type__c','Plan');row.put('Active__c',true);}
            if(module=='tasks'){row.put('Type__c','Task');row.put('Status__c','Open');row.put('Priority__c','P2');}
            if(module=='skills'){row.put('Type__c','Skill');row.put('Skill_Status__c','Active');row.put('Category__c','CAREER');row.put('Input_Type__c','Minutes');row.put('Active__c',true);}
            if(module=='knowledge'){row.put('Type__c','Learning');row.put('Active__c',true);}
            if(module=='phases'){row.put('Status__c','Planned');legacyPhase(row);}
        }
        apply(p,module,row,input,createRow);
        if(createRow)Database.insert(row,AccessLevel.USER_MODE);
        else {
            SObject change=Schema.getGlobalDescribe().get(OBJECTS.get(module)).newSObject(row.Id);
            for(String f:input.keySet())if(f!='parentKey')change.put(f,row.get(f));
            if(module=='plans')change.put('Settings_JSON__c',null);
            Database.update(change,AccessLevel.USER_MODE);
        }
        return view(find(p,module,(String)row.get('External_Key__c')),module);
    }
    public static void legacyPhase(SObject row){
        Map<String,Schema.SObjectField> fs=Schema.SObjectType.Mark07_Phase__c.fields.getMap();
        if(fs.containsKey('Phase_Code__c')){
            Integer len=fs.get('Phase_Code__c').getDescribe().getLength();
            String k=(String)row.get('External_Key__c');row.put('Phase_Code__c',k.right(Math.min(k.length(),len)));
        }
    }
    public static void apply(Mark07_Profile__c p,String module,SObject row,Map<String,Object> input,Boolean createRow){
        Set<String> allowed=new Set<String>(EDITS.get(module).split(','));
        if(module=='phases' && !createRow)allowed.remove('Experience__c');
        if(module=='config'){
            M07Api.require(new Set<String>{'Daily Task','Metric','Reflection Tag'}.contains((String)row.get('Type__c')),'Scoring rules and skills use dedicated configuration');
        }
        for(String f:input.keySet()){
            if(module=='phases' && f=='parentKey'){
                String parentKey=M07Api.str(input.get(f));
                Id parentId=parentKey==null?null:find(p,'phases',parentKey).Id;
                // Parent is assigned only on creation to prevent cycles and preserve history.
                M07Api.require(createRow,'Phase parent is immutable');row.put('Parent_Phase__c',parentId);continue;
            }
            M07Api.require(allowed.contains(f),'Unsupported field '+f);
            assign(row,f,input.get(f));
        }
        if(module=='plans')M07Api.require(!String.isBlank((String)row.get('Name')) && row.get('Due_Date__c')!=null && (Date)row.get('Due_Date__c')>Date.today(),'Plan name and a future date required');
        if(module=='actions')M07Api.require(new Set<String>{'Goal','Problem','Learning Implementation'}.contains((String)row.get('Type__c')),'Invalid action type');
        if(module=='tasks')M07Api.require(row.get('Status__c')!='Completed' && new Set<String>{'Task','Long Term Task'}.contains((String)row.get('Type__c')),'Invalid task type');
        if(module=='tasks' || module=='knowledge'){
            String sk=(String)row.get('Skill_Key__c');if(!String.isBlank(sk))find(p,'skills',sk);
        }
        if(module=='skills'){
            M07Api.require(new Set<String>{'CAREER','CREATIVITY','PERSONALITY','HEALTH','SPIRITUALITY'}.contains((String)row.get('Category__c')),'Invalid skill category');
            String setting=(String)row.get('Settings_JSON__c');
            if(!String.isBlank(setting)){
                M07Engine.Skill skill=(M07Engine.Skill)JSON.deserialize(setting,M07Engine.Skill.class);
                M07Api.require(skill.targetMinutes==null || (skill.targetMinutes>0 && skill.targetMinutes<=1440),'Invalid target minutes');
                M07Api.require(skill.priority==null || (skill.priority>=1 && skill.priority<=5),'Invalid priority');
            }
        }
        if(module=='phases'){
            Date startDate=(Date)row.get('Start_Date__c'),endDate=(Date)row.get('End_Date__c');
            M07Api.require(startDate!=null && (endDate==null || endDate>=startDate),'Invalid phase dates');
        }
    }
    public static void assign(SObject row,String f,Object v){
        Schema.DescribeFieldResult d=row.getSObjectType().getDescribe().fields.getMap().get(f).getDescribe();
        if(v==null){row.put(f,null);return;}
        Schema.DisplayType t=d.getType();
        if(t==Schema.DisplayType.Date)row.put(f,M07Api.day(String.valueOf(v)));
        else if(t==Schema.DisplayType.DateTime)row.put(f,(Datetime)JSON.deserialize(JSON.serialize(v),Datetime.class));
        else if(t==Schema.DisplayType.Boolean)row.put(f,(Boolean)v);
        else if(t==Schema.DisplayType.Double || t==Schema.DisplayType.Integer || t==Schema.DisplayType.Currency || t==Schema.DisplayType.Percent)row.put(f,Decimal.valueOf(String.valueOf(v)));
        else{
            String s=String.valueOf(v);
            M07Api.require(s.length()<=d.getLength(),'Field too long '+f);
            if(f.endsWith('_JSON__c'))JSON.deserializeUntyped(s);
            row.put(f,s);
        }
    }
}
