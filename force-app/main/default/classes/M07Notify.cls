public with sharing class M07Notify {
    private static HttpResponse post(String endpoint,String contentType,String body){
        HttpRequest req=new HttpRequest();
        req.setEndpoint(Test.isRunningTest()?endpoint.replace('callout:','https://example.invalid/'):endpoint);req.setMethod('POST');req.setTimeout(5000);
        req.setHeader('Content-Type',contentType);
        req.setBody(body);
        return new Http().send(req);
    }
    public static Boolean push(String token,String title,String message,String route,String tag){
        return pushStatus(token,title,message,route,tag)=='ACCEPTED';
    }
    public static String pushStatus(String token,String title,String message,String route,String tag){
        if(String.isBlank(token))return 'NO_DEVICE';
        try{
            String project=Label.M07_Firebase_Project;
            if(!Test.isRunningTest() && !Pattern.matches('[a-z][a-z0-9-]{4,29}',project))return 'PROJECT_NOT_CONFIGURED';
            HttpResponse r=post('callout:M07_Firebase/v1/projects/'+project+'/messages:send','application/json',
                JSON.serialize(new Map<String,Object>{'message'=>new Map<String,Object>{
                    'token'=>token,'data'=>new Map<String,String>{'title'=>title,'body'=>message,'route'=>route,'tag'=>tag},
                    'webpush'=>new Map<String,Object>{'headers'=>new Map<String,String>{'TTL'=>'10800','Urgency'=>'high'}}}}));
            if(r.getStatusCode()==200 && ((Map<String,Object>)JSON.deserializeUntyped(r.getBody())).containsKey('name'))return 'ACCEPTED';
            // Never return upstream response bodies, tokens or credential details.
            if(r.getStatusCode()==404)return 'DEVICE_OR_PROJECT_NOT_FOUND';
            if(r.getStatusCode()==401||r.getStatusCode()==403)return 'FIREBASE_AUTHORIZATION_FAILED';
            return 'FIREBASE_HTTP_'+r.getStatusCode();
        }catch(CalloutException e){return 'FIREBASE_CALLOUT_FAILED';}
        catch(Exception e){return 'FIREBASE_RESPONSE_INVALID';}
    }
    public static Boolean telegram(String message){
        try{
            String chat=Label.M07_Telegram_Chat;
            if(!Test.isRunningTest() && (Label.M07_Notification_Owner!=String.valueOf(UserInfo.getUserId()) || !Pattern.matches('-?[0-9]+',chat)))return false;
            HttpResponse r=post('callout:M07_Telegram/sendMessage','application/json',
                JSON.serialize(new Map<String,Object>{'chat_id'=>chat,'text'=>message}));
            return r.getStatusCode()==200 && ((Map<String,Object>)JSON.deserializeUntyped(r.getBody())).get('ok')==true;
        }catch(Exception e){return false;}
    }
}
