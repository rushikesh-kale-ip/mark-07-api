public with sharing class M07ReminderJob implements Queueable {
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
    public void execute(QueueableContext context){
        runAt(System.now());
    }
    public static void runAt(Datetime now){
        Id pid=M07Api.profile(false).Id;
        M07Studio.Settings prefs=M07Studio.getSettings(pid);
        // Unconfigured legacy profiles still receive plan and log reminders.
        // Defaults are transient; do not alter the saved reward/rank configuration.
        if(prefs.enabled==null){
            prefs=new M07Studio.Settings();
            prefs.enabled=true;prefs.firstHour=9;prefs.lastHour=21;prefs.frequency=3;
            prefs.dailyCap=8;prefs.retention=14;
            prefs.channels=new Map<String,String>{'plan'=>'inbox','log'=>'inbox'};
            prefs.goals=new List<M07Studio.Goal>();
        }
        if(prefs.enabled)M07Delivery.run(pid,now,prefs);
    }
}
