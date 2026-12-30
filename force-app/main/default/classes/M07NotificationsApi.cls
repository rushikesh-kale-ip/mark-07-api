@RestResource(urlMapping='/mark07/v1/notifications/*')
global with sharing class M07NotificationsApi {
    private static Mark07_Profile__c linked(){
        Id pid=M07Api.profile(false).Id;
        return [SELECT Id,Push_Token__c FROM Mark07_Profile__c WHERE Id=:pid LIMIT 1];
    }
    private static void result(Object data){M07Api.send(200,new Map<String,Object>{'ok'=>true,'data'=>data});}
    private static void error(){M07Api.send(400,new Map<String,Object>{'ok'=>false,'error'=>'Notification request failed'});}
    private static void headers(){RestContext.response.addHeader('Cache-Control','private, no-store');RestContext.response.addHeader('Content-Type','application/json');}
    @HttpGet global static void status(){
        headers();
        try{result(new Map<String,Object>{'enabled'=>!String.isBlank(linked().Push_Token__c)});}catch(Exception e){error();}
    }
    @HttpPut global static void save(){
        headers();
        try{
            Mark07_Profile__c p=linked();Map<String,Object> body=M07Api.body();
            String token=(String)body.get('token');
            M07Api.require(body.keySet()==new Set<String>{'token'} && !String.isBlank(token) && token.length()<=4096 && Pattern.matches('[A-Za-z0-9:_-]+',token),'Invalid token');
            update new Mark07_Profile__c(Id=p.Id,Push_Token__c=token);
            result(new Map<String,Object>{'enabled'=>true});
        }catch(Exception e){error();}
    }
    @HttpDelete global static void disable(){
        headers();
        try{
            Mark07_Profile__c p=linked();
            update new Mark07_Profile__c(Id=p.Id,Push_Token__c=null);
            result(new Map<String,Object>{'enabled'=>false});
        }catch(Exception e){error();}
    }
    @HttpPost global static void testPush(){
        headers();
        try{
            Mark07_Profile__c p=linked();
            Boolean accepted=M07Notify.push(p.Push_Token__c,'MARK 07','Notifications are connected.','/notification-settings','m07-test');
            if(!accepted){error();return;}
            result(new Map<String,Object>{'accepted'=>true});
        }catch(Exception e){error();}
    }
}
