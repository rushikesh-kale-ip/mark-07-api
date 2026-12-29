public with sharing class M07V2Engine {
    public static final String VERSION='daily-2026-12-r2';
    public class Result {
        public Map<String,Decimal> scores=new Map<String,Decimal>();
        public Map<String,Object> series=new Map<String,Object>();
        public Map<String,String> scoreUnits=new Map<String,String>();
        public Map<String,Boolean> finalized=new Map<String,Boolean>();
        public Map<String,Integer> categoryXP=new Map<String,Integer>();
        public Map<String,Integer> skillXP=new Map<String,Integer>();
        public Map<String,Object> explanation=new Map<String,Object>();
        public Integer xp=0;
        public Boolean logged=false,worked=false,workExcluded=false;
        public Decimal dailyStrain,saved;
    }
    public static Decimal n(Map<String,Object> values,String k){return M07V2Inputs.readNumber(values.get(k));}
    private static String s(Map<String,Object> values,String k){return M07Api.str(values.get(k));}
    public static Decimal clip(Decimal x){return x==null?null:Math.min(100,Math.max(0,x));}
    public static Decimal rounded(Decimal x){return x==null?null:x.setScale(2,RoundingMode.HALF_UP);}
    public static Decimal p(Decimal x){return x==null?null:25*(x-1);}
    public static Decimal mean(List<Decimal> vals){
        Decimal sumValue=0;Integer size=0;
        for(Decimal v:vals)if(v!=null){sumValue+=v;size++;}
        return size==0?null:sumValue/size;
    }
    public static Decimal weighted(List<Decimal> vals,List<Integer> weights){
        Decimal sumValue=0;Integer total=0;
        for(Integer i=0;i<vals.size();i++)if(vals[i]!=null){sumValue+=vals[i]*weights[i];total+=weights[i];}
        return total==0?null:sumValue/total;
    }
    private static Decimal r(Map<String,Object> values,List<String> keys){
        List<Decimal> vals=new List<Decimal>();
        for(String k:keys)vals.add(n(values,k));
        Decimal avg=mean(vals);return avg==null?null:20*avg;
    }
    private static Decimal practices(Map<String,Object> values,List<String> keys){
        List<Decimal> vals=new List<Decimal>();for(String k:keys)vals.add(p(n(values,k)));return mean(vals);
    }
    private static Decimal clock(String t){
        if(t==null)return null;List<String> parts=t.split(':');return Decimal.valueOf(parts[0])+Decimal.valueOf(parts[1])/60;
    }
    private static Decimal dist(Decimal a,Decimal b){Decimal d=Math.abs(a-b);return Math.min(d,24-d);}
    private static Boolean greater(Decimal x,Decimal y){return x!=null&&x>y;}
    private static Integer points(Integer cap,Decimal val){return val==null?0:(cap*clip(val)/100).setScale(0,RoundingMode.FLOOR).intValue();}
    public static Result calculate(Map<String,Object> inputs,Integer completedTasks){
        Result result=new Result();Map<String,Decimal> sc=result.scores;
        Map<String,Object> h=M07V2Inputs.section(inputs,'health'),c=M07V2Inputs.section(inputs,'career'),w=M07V2Inputs.section(inputs,'wellness'),
            m=M07V2Inputs.section(inputs,'mental'),f=M07V2Inputs.section(inputs,'finance'),j=M07V2Inputs.section(inputs,'reflection');
        Map<String,Object> schema=M07V2Inputs.dictionary();Integer requiredSlots=0,answeredSlots=0;
        for(String sec:schema.keySet()){
            Map<String,Object> vals=M07V2Inputs.section(inputs,sec),defs=M07V2Inputs.objectMap(schema.get(sec));
            Boolean done=M07V2Inputs.complete(sec,vals,defs);
            for(String fieldKey:defs.keySet()){
                Map<String,Object> def=M07V2Inputs.objectMap(defs.get(fieldKey));
                if(def.get('type')=='rating'||def.get('type')=='money')result.series.put(sec+'.'+fieldKey,n(vals,fieldKey));
            }
            result.finalized.put(sec,done);
            if(done)result.logged=true;
            for(String k:defs.keySet())if(M07V2Inputs.needs(sec,k,M07V2Inputs.objectMap(defs.get(k)),vals)&&s(vals,k)!='NA'){
                requiredSlots++;
                if(vals.containsKey(k)&&vals.get(k)!=null&&(k!='friction'||!M07V2Inputs.strings(vals.get(k)).isEmpty()))answeredSlots++;
            }
        }
        sc.put('coverage',requiredSlots==0?null:100.0*answeredSlots/requiredSlots);
        result.explanation.put('coverage',new Map<String,Object>{'answered'=>answeredSlots,'eligible'=>requiredSlots});
        Decimal quality=n(h,'sleepQuality'),energy=n(h,'morningEnergy'),bed=clock(s(h,'bedtime')),wake=clock(s(h,'wakeTime'));
        Decimal hours,sleepBase,sleepValue,timing,shortfall;
        if(quality==1){hours=0;sleepBase=0;sleepValue=0;}
        else if(bed!=null&&wake!=null&&bed!=wake){
            hours=wake-bed;if(hours<0)hours+=24;
            timing=(dist(bed,23)+dist(wake,7))/2;shortfall=Math.max(0,8-hours);
            if(quality!=null){
                sleepBase=0.6*clip(100*hours/8)+0.4*p(quality);
                if(energy!=null)sleepValue=clip(10*(quality+energy-timing-shortfall));
            }
        }
        sc.put('sleep',sleepValue);result.series.put('sleepHours',hours);
        result.series.put('bedtime',bed==null?null:bed<12?bed+24:bed);result.series.put('wakeTime',wake);
        result.explanation.put('sleep',new Map<String,Object>{'timeInBed'=>hours,'timingPenalty'=>timing,'shortfall'=>shortfall});
        sc.put('hygiene',r(h,new List<String>{'skin','hair','body','oral'}));sc.put('nutrition',r(h,new List<String>{'badFood','goodFood','water'}));
        Decimal move=mean(new List<Decimal>{n(h,'gym'),n(h,'cardio'),n(h,'yoga'),n(h,'surya')});
        Decimal med=n(h,'meditation'),outdoor=s(h,'outdoor')=='Yes'?100:null;
        sc.put('activity',weighted(new List<Decimal>{move==null?null:move*20,med==null?null:med*20,outdoor},new List<Integer>{5,5,3}));
        sc.put('health',weighted(new List<Decimal>{sc.get('activity'),sleepValue,sc.get('nutrition'),sc.get('hygiene')},new List<Integer>{30,30,30,10}));
        Decimal gym=n(h,'gym'),cardio=n(h,'cardio'),yoga=n(h,'yoga'),breathing=n(h,'pranayama');
        sc.put('strength',p(gym));sc.put('endurance',mean(new List<Decimal>{p(gym),p(cardio)}));
        sc.put('stamina',mean(new List<Decimal>{p(breathing),p(cardio)}));sc.put('mobility',p(yoga));sc.put('flexibility',p(yoga));
        sc.put('energy',p(energy));sc.put('willpower',p(med));
        Decimal food=weighted(new List<Decimal>{p(n(h,'goodFood')),p(n(h,'badFood'))},new List<Integer>{80,20});
        Decimal calming=mean(new List<Decimal>{p(med),p(breathing),p(yoga)});
        Decimal recovery,adjustment;
        if(sleepBase!=null&&energy!=null){
            recovery=weighted(new List<Decimal>{sleepBase,p(energy),food,p(n(h,'water')),calming},new List<Integer>{50,20,15,5,10});
            if(gym!=null||s(h,'gym')=='NA'){
                Decimal heavy=gym==5?1:gym==4?0.5:0;adjustment=10*heavy*(1-sleepBase/100);recovery=clip(recovery-adjustment);
            }
        }
        sc.put('recovery',recovery);result.explanation.put('recovery',new Map<String,Object>{'sleepBase'=>sleepBase,'loadAdjustment'=>adjustment,'status'=>result.finalized.get('health')?'final':'provisional'});
        sc.put('career',r(c,new List<String>{'office','grind','sideHustle'}));
        sc.put('execution',practices(c,new List<String>{'grind','sideHustle'}));
        sc.put('wellness',r(w,new List<String>{'creative','learning','entertainment','spiritual','mpds','switching','timeManagement'}));
        sc.put('intelligence',weighted(new List<Decimal>{p(n(c,'grind')),p(n(w,'learning')),p(n(w,'creative'))},new List<Integer>{40,35,25}));
        sc.put('discipline',practices(w,new List<String>{'timeManagement','switching','mpds'}));
        Decimal comfort;
        if(s(h,'outdoor')=='Yes'||s(w,'spontaneous')=='Yes')comfort=100;
        else if(s(h,'outdoor')=='NA'&&s(w,'spontaneous')=='No'&&s(h,'dayType')!='Recovery')comfort=0;
        sc.put('comfortZone',comfort);
        Decimal balance,thoughtEase,behaviourControl,emotionCode,thoughtWeight,negativeWeight;
        if(m.containsKey('emotions')){
            Set<String> positives=new Set<String>{'Happiness','Excitement','Peace','Satisfaction','Gratitude','Confidence','Hope'};
            Integer signValue=0;for(String v:M07V2Inputs.strings(m.get('emotions')))signValue+=positives.contains(v)?1:-1;
            emotionCode=signValue>0?5:signValue<0?0:3;Decimal intensity=n(m,'emotionIntensity');
            if(signValue==0)balance=50;else if(intensity!=null)balance=50+10*(signValue>0?1:-1)*intensity;
        }
        if(m.containsKey('patterns')){
            thoughtWeight=3*M07V2Inputs.strings(m.get('patterns')).size();Decimal intensity=n(m,'thoughtIntensity');
            if(thoughtWeight==0)thoughtEase=100;else if(intensity!=null)thoughtEase=100*(1-Math.min(thoughtWeight/9,1)*intensity/5);
        }
        if(m.containsKey('behaviours')){negativeWeight=3*M07V2Inputs.strings(m.get('behaviours')).size();behaviourControl=100*(1-Math.min(negativeWeight/9,1));}
        result.series.put('emotion',emotionCode);result.series.put('thoughts',thoughtWeight);result.series.put('negative',negativeWeight);
        Decimal good=n(m,'goodFeeling'),bad=n(m,'badFeeling'),happy=good==null||bad==null?null:100*good/(good+bad);
        sc.put('happiness',happy);sc.put('mental',weighted(new List<Decimal>{balance,thoughtEase,behaviourControl,happy},new List<Integer>{35,25,15,25}));
        Decimal switching=n(w,'switching'),timeM=n(w,'timeManagement');
        sc.put('focus',switching==null||timeM==null?null:weighted(new List<Decimal>{p(switching),p(timeM),sleepBase,thoughtEase,p(med)},new List<Integer>{30,25,20,15,10}));
        Decimal mpds=n(w,'mpds'),impulse=n(f,'impulse'),controlValue=mean(new List<Decimal>{mpds,impulse==null?null:6-impulse});
        sc.put('selfControl',controlValue==null?null:20*controlValue);
        Decimal reaction=n(j,'reaction');
        sc.put('control',weighted(new List<Decimal>{n(j,'effort'),reaction==null?null:20*reaction},new List<Integer>{70,30}));
        Decimal office=n(c,'office');
        List<String> friction=M07V2Inputs.strings(j.get('friction'));
        if(office!=null&&j.containsKey('dayMode')&&j.containsKey('friction')&&!friction.isEmpty()){
            Boolean drained=friction.contains('Physically drained')||new Set<String>{'Drained and pushing','Grind and Burnout'}.contains(s(j,'dayMode'));
            result.dailyStrain = (office <= 2 ? 70 : 0)
            + (friction.contains('Overcommitted') ? 15 : 0)
            + (drained ? 15 : 0);
                }
        result.worked=office!=null||greater(n(c,'grind'),1)||n(c,'sideHustle')==5;
        result.workExcluded=new Set<String>{'Recovery','Holiday','Emergency'}.contains(s(h,'dayType'));
        result.saved=n(f,'saved');
        Boolean movementDone=s(h,'outdoor')=='Yes'||s(h,'dayType')=='Recovery';
        for(String k:new List<String>{'gym','cardio','yoga','surya','pranayama','meditation'})if(greater(n(h,k),1))movementDone=true;
        Decimal healthActions=weighted(new List<Decimal>{100,sc.get('nutrition'),movementDone?100:0,sc.get('hygiene')},new List<Integer>{30,30,30,10});
        Decimal wellnessActions=practices(w,new List<String>{'creative','learning','spiritual','mpds','switching','timeManagement'});
        result.categoryXP.put('HEALTH',result.finalized.get('health')?points(25,healthActions):0);
        result.categoryXP.put('CAREER',result.finalized.get('career')?points(20,sc.get('execution')):0);
        result.categoryXP.put('WELLNESS',result.finalized.get('wellness')?points(20,wellnessActions):0);
        result.categoryXP.put('MENTAL', result.finalized.get('mental') ? 10 : 0);
        result.categoryXP.put('REFLECTION', result.finalized.get('reflection') ? 10 : 0);
        result.categoryXP.put('TASKS',Math.min(15,5*completedTasks));
        if(result.finalized.get('wellness')&&greater(n(w,'learning'),1)&&!String.isBlank(s(w,'skill')))
            result.skillXP.put(s(w,'skill'),Math.min(result.categoryXP.get('WELLNESS'),n(w,'learning').intValue()));
        for(Integer val:result.categoryXP.values())result.xp+=val;
        sc.put('xp',result.xp);result.scoreUnits.put('xp','points');
        life(result,null);
        return result;
    }
    public static void life(Result result,Decimal economic){
        result.scores.put('economic',economic);
        List<Decimal> values=new List<Decimal>();
        for(String k:new List<String>{'health','career','wellness','mental','control'}){
            String sec=k=='control'?'reflection':k;
            values.add(result.finalized.get(sec)==true?result.scores.get(k):null);
        }
        values.add(economic);
        result.scores.put('life',weighted(values,new List<Integer>{30,20,15,20,10,5}));
    }
    public static String unit(String keyValue){
        if(keyValue=='xp')return 'points';
        if(keyValue=='sleepHours')return 'hours';
        if(keyValue=='bedtime'||keyValue=='wakeTime')return 'clockHours';
        if(new Set<String>{'actualBalance','balance','allocated','finance.saved'}.contains(keyValue))return 'INR';
        if(new Set<String>{'emotion','thoughts','negative'}.contains(keyValue))return 'weight';
        if(keyValue=='reflection.effort'||keyValue=='reflection.outcome')return 'percent';
        if(keyValue.contains('.'))return 'rating';
        return 'score';
    }
    public static void finish(Result result){
        for(String k:new List<String>(result.scores.keySet())){
            result.scores.put(k,rounded(result.scores.get(k)));
            if(k!='xp')result.scoreUnits.put(k,'score');
        }
    }
}
