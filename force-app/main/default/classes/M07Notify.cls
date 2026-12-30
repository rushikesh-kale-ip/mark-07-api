public with sharing class M07Notify {
    public class NotifyException extends Exception {}
    @TestVisible private static String googleToken;
    private static String b64(Blob data){
        return EncodingUtil.base64Encode(data).replace('+','-').replace('/','_').replace('=','');
    }
    private static HttpResponse post(String endpoint,String contentType,String body,String bearer){
        HttpRequest req=new HttpRequest();
        req.setEndpoint(Test.isRunningTest()?endpoint.replace('callout:','https://example.invalid/'):endpoint);req.setMethod('POST');req.setTimeout(5000);
        req.setHeader('Content-Type',contentType);
        if(bearer!=null)req.setHeader('Authorization','Bearer '+bearer);
        req.setBody(body);
        return new Http().send(req);
    }
    private static String accessToken(){
        if(googleToken!=null)return googleToken;
        if(String.isBlank(Label.M07_Google_Service_Account)||Label.M07_Google_Service_Account=='UNCONFIGURED')throw new NotifyException('Firebase service account not configured');
        Long now=DateTime.now().getTime()/1000;
        String jwt=b64(Blob.valueOf('{"alg":"RS256","typ":"JWT"}'))+'.'+b64(Blob.valueOf(JSON.serialize(new Map<String,Object>{
            'iss'=>Label.M07_Google_Service_Account,'scope'=>'https://www.googleapis.com/auth/firebase.messaging',
            'aud'=>'https://oauth2.googleapis.com/token','iat'=>now,'exp'=>now+3600})));
        jwt+='.'+b64(Crypto.signWithCertificate('RSA-SHA256',Blob.valueOf(jwt),'M07_Firebase'));
        HttpResponse r=post('callout:M07_GoogleToken/token','application/x-www-form-urlencoded',
            'grant_type='+EncodingUtil.urlEncode('urn:ietf:params:oauth:grant-type:jwt-bearer','UTF-8')+'&assertion='+EncodingUtil.urlEncode(jwt,'UTF-8'),null);
        if(r.getStatusCode()!=200)throw new NotifyException('Firebase authentication failed');
        googleToken=(String)((Map<String,Object>)JSON.deserializeUntyped(r.getBody())).get('access_token');
        if(String.isBlank(googleToken))throw new NotifyException('Firebase access token missing');
        return googleToken;
    }
    public static Boolean push(String token,String title,String message,String route,String tag){
        if(String.isBlank(token))return false;
        try{
            String project=Label.M07_Firebase_Project;
            if(!Test.isRunningTest() && !Pattern.matches('[a-z][a-z0-9-]{4,29}',project))return false;
            HttpResponse r=post('callout:M07_FCM/v1/projects/'+project+'/messages:send','application/json',
                JSON.serialize(new Map<String,Object>{'message'=>new Map<String,Object>{
                    'token'=>token,'data'=>new Map<String,String>{'title'=>title,'body'=>message,'route'=>route,'tag'=>tag},
                    'webpush'=>new Map<String,Object>{'headers'=>new Map<String,String>{'TTL'=>'10800','Urgency'=>'high'}}}}),accessToken());
            return r.getStatusCode()==200 && ((Map<String,Object>)JSON.deserializeUntyped(r.getBody())).containsKey('name');
        }catch(Exception e){return false;}
    }
    public static Boolean telegram(String message){
        try{
            String chat=Label.M07_Telegram_Chat;
            if(!Test.isRunningTest() && (Label.M07_Notification_Owner!=String.valueOf(UserInfo.getUserId()) || !Pattern.matches('-?[0-9]+',chat)))return false;
            HttpResponse r=post('callout:M07_Telegram/sendMessage','application/json',
                JSON.serialize(new Map<String,Object>{'chat_id'=>chat,'text'=>message}),null);
            return r.getStatusCode()==200 && ((Map<String,Object>)JSON.deserializeUntyped(r.getBody())).get('ok')==true;
        }catch(Exception e){return false;}
    }
}
