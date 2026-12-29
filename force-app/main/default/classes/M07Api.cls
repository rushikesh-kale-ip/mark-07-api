public with sharing class M07Api {
    public class ApiException extends Exception {}
    public static void require(Boolean ok,String message){if(ok!=true)throw new ApiException(message);}
    public static void send(Integer status,Object data){
        RestContext.response.statusCode=status;
        RestContext.response.responseBody=Blob.valueOf(JSON.serialize(data,false));
    }
    public static Mark07_Profile__c profile(Boolean lockRow){
        Id actor=UserInfo.getUserId();
        List<Mark07_Profile__c> rows;
        if(lockRow)rows=[SELECT Id,External_Key__c,Journey_Start_Date__c,Total_XP__c,Current_Streak__c,Longest_Streak__c,Last_Recorded_Date__c,Rank__c,Level__c,Display_Name__c,V2_Start_Date__c,Opening_Balance__c,Savings_Goal__c FROM Mark07_Profile__c WHERE User__c=:actor AND Active__c=true WITH USER_MODE LIMIT 2 FOR UPDATE];
        else rows=[SELECT Id,External_Key__c,Journey_Start_Date__c,Total_XP__c,Current_Streak__c,Longest_Streak__c,Last_Recorded_Date__c,Rank__c,Level__c,Display_Name__c,V2_Start_Date__c,Opening_Balance__c,Savings_Goal__c FROM Mark07_Profile__c WHERE User__c=:actor AND Active__c=true WITH USER_MODE LIMIT 2];
        require(rows.size()==1,'Expected one active profile');
        return rows[0];
    }
    public static Map<String,Object> body(){
        Blob b=RestContext.request.requestBody;
        require(b!=null && b.size()>0 && b.size()<=250000,'Expected JSON body, max 250 KB');
        return (Map<String,Object>)JSON.deserializeUntyped(b.toString());
    }
    public static String param(String k){return RestContext.request.params.get(k);}
    public static String str(Object o){return o==null?null:String.valueOf(o);}
    public static Integer num(Decimal n){return n==null?0:n.intValue();}
    public static Date day(String v){require(!String.isBlank(v) && Pattern.matches('\\d{4}-\\d{2}-\\d{2}',v),'Expected YYYY-MM-DD');return Date.valueOf(v);}
    public static String key(Mark07_Profile__c p,String suffix){
        String raw=p.External_Key__c+'-'+suffix;
        return raw.length()<=100?raw:'m07-'+EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(raw)));
    }
    public static String newKey(Mark07_Profile__c p,String entity){return key(p,entity+'-'+EncodingUtil.convertToHex(Crypto.generateAesKey(128)));}
    public static void run(String module){
        RestContext.response.addHeader('Content-Type','application/json; charset=UTF-8');
        RestContext.response.addHeader('Cache-Control','private, no-store');
        Savepoint sp;
        try{
            String method=RestContext.request.httpMethod;
            Boolean writeOp=method!='GET';
            if(writeOp)sp=Database.setSavepoint();
            Mark07_Profile__c p=profile(writeOp);
            String path=RestContext.request.requestURI.substringAfter('/mark07/v1/'+module);
            List<String> parts=new List<String>();
            for(String s:path.split('/'))if(s!='')parts.add(EncodingUtil.urlDecode(s,'UTF-8'));
            require(parts.size()<=2,'Invalid path');
            String k=parts.isEmpty()?null:parts[0];
            String action=parts.size()==2?parts[1]:null;
            Object data;
            if(writeOp && p.V2_Start_Date__c!=null && (module=='daily'||module=='backup'||(module=='tasks'&&action=='complete')))
                throw new ApiException('Daily tracking has moved to v2; use the new endpoint');
            if(module=='daily'){
                require(k!=null && action==null,'Date required');
                Date dt=day(k);
                if(method=='GET')data=M07Daily.read(p,dt);
                else {require(method=='PUT','Unsupported method');data=M07Daily.save(p,dt,body(),null);}
            }else if(module=='tasks' && action=='complete'){
                require(method=='POST' && k!=null,'Unsupported method');
                data=M07Daily.complete(p,k);
            }else if(module=='notifications' && method=='DELETE'){
                require(k!=null && action==null,'Key required');data=M07Daily.dismiss(p,k);
            }else if(module=='calendar' || module=='progress' || module=='rewards'){
                require(method=='GET' && k==null,'Unsupported method');data=M07History.read(p,module);
            }else if(module=='backup'){
                require(action==null,'Invalid backup path');data=M07Backup.run(p,method,k);
            }else{
                require(action==null,'Invalid path');data=M07Catalog.run(p,module,method,k);
            }
            if(sp!=null)Database.releaseSavepoint(sp);
            send(200,new Map<String,Object>{'ok'=>true,'data'=>data});
        }catch(ApiException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(400,e.getMessage());}
        catch(M07Engine.BadInputException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(400,e.getMessage());}
        catch(JSONException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(400,'Invalid JSON');}
        catch(TypeException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(400,'Invalid value type');}
        catch(QueryException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(403,'Read access or query conflict');}
        catch(DmlException e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(409,'Write rejected; check permissions, validation and duplicate keys');}
        catch(Exception e){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}fail(500,'MARK 07 request failed');}
    }
    private static void fail(Integer code,String reason){send(code,new Map<String,Object>{'ok'=>false,'error'=>reason});}
}
