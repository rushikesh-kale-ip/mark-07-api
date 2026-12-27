public with sharing class M07Score {
    private M07Engine.Day d;
    private M07Engine.Context ctx;
    private M07Engine.Result res;
    private Set<String> skip=new Set<String>();
    private Map<String,Decimal> progress=new Map<String,Decimal>();
    private Decimal done=0;
    private Set<String> incomplete=new Set<String>();
    private String section;
    private void missing(String key) {
        res.pending.add(key);
        if(section!=null)incomplete.add(section);
    }
    private Integer planned=0, answered=0;
    public M07Score(M07Engine.Day d,M07Engine.Context ctx,M07Engine.Result res) {
        this.d=d; this.ctx=ctx; this.res=res;
    }
    private Decimal mean(List<Decimal> values) {
        Decimal total=0;
        Integer n=0;
        for (Decimal v:values) if(v!=null){total+=v;n++;}
        return n==0 ? null : (total/n).setScale(2);
    }
    private Decimal metric(String key) {
        if(skip.contains(key)) return null;
        Integer v=d.ratings.get(key);
        if(v==null) {missing(key);return null;}
        Boolean inverse=new Set<String>{'anxiety','overthinking','comparison','mpds','low-mood','money-stress'}.contains(key);
        return inverse ? (5-v)*25 : (v-1)*25;
    }
    private Decimal track(String key,Decimal value) {
        if(skip.contains(key)){res.excluded.add(key);return null;}
        planned++;
        if(value==null){missing(key);return null;}
        done+=value;answered++;
        return value;
    }
    private Decimal action(String key){return track(key,d.actions.get(key));}
    private Decimal best(String key,List<String> choices) {
        Decimal top;
        Boolean hasEligibleAction =false;
        for(String k:choices) {
            if(skip.contains(k))continue;
            hasEligibleAction =true;
            Integer v=d.actions.get(k);
            if(v!=null && (top==null || v>top))top=v;
        }
        return hasEligibleAction  ? track(key,top) : null;
    }
    private Decimal weighted(Map<String,Integer> weights,Map<String,Decimal> data) {
        Decimal sumVal=0,den=0;
        for(String key:weights.keySet()){
            Integer w=weights.get(key);
            M07Engine.check(w!=null && w>=0,'Invalid weight for '+key);
            if(data.get(key)==null) continue;
            sumVal+=data.get(key)*w;den+=w;
        }
        return den==0 ? null : (sumVal/den).setScale(2);
    }
    private Decimal control() {
        if(d.effort=='Not applicable' || skip.contains('control'))return null;
        if(d.effort=='No')return 25;
        if(d.effort=='Partly')return 50;
        if(d.effort=='Yes'){
            if(d.expected=='Yes' || d.response=='Accepted it')return 100;
            if(d.response=='Affected but recovered')return 85;
            if(d.response=='Still affected')return 70;
        }
        res.pending.add('control');return null;
    }
    private void skills() {
        Integer totalMinutes=0;
        Map<String,Decimal> sumBy=new Map<String,Decimal>(), weightBy=new Map<String,Decimal>();
        Set<String> keys=new Set<String>();
        keys.addAll(d.scheduled);keys.addAll(d.practice.keySet());
        Integer weekday=Math.mod(Date.newInstance(1900,1,1).daysBetween(d.day),7)+1;
        for(String idKey:ctx.skills.keySet()){
            M07Engine.Skill def=ctx.skills.get(idKey);
            if(def.weekdays!=null && def.weekdays.contains(weekday))keys.add(idKey);
        }
        for(String idKey:keys) {
            M07Engine.Skill def=ctx.skills.get(idKey);
            M07Engine.check(def!=null && def.targetMinutes>0 && def.priority>0,'Invalid or inactive skill '+idKey);
            Integer mins=d.practice.get(idKey);
            if(mins!=null) {
                M07Engine.check(mins>=0 && mins<=1440,'Invalid practice minutes.');
                totalMinutes+=mins;res.practice.put(idKey,mins);
            }
            if(skip.contains('practice') || skip.contains(idKey)) continue;
            if(!d.scheduled.contains(idKey) && (def.weekdays==null || !def.weekdays.contains(weekday)))continue;
            String cat=def.category;
            Decimal pct=mins==null ? null : Math.min(100.0,100.0*mins/def.targetMinutes);
            section=cat;
            track(idKey,pct);
            if(!sumBy.containsKey(cat)){sumBy.put(cat,0);weightBy.put(cat,0);}
            weightBy.put(cat,weightBy.get(cat)+def.priority);
            if(pct!=null)sumBy.put(cat,sumBy.get(cat)+pct*def.priority);
        }
        M07Engine.check(totalMinutes<=1440,'Practice exceeds one day.');
        for(String cat:sumBy.keySet())progress.put(cat,(sumBy.get(cat)/weightBy.get(cat)).setScale(2));
    }
    public void compute(){
        M07Engine.check(new Set<String>{'Normal','Weekend','Holiday','Recovery','Travel','Emergency','Custom'}.contains(d.mode),'Unknown day mode.');
        skip.addAll(ctx.disabled);skip.addAll(d.exempt);
        if(new Set<String>{'Weekend','Holiday','Recovery','Travel','Emergency'}.contains(d.mode))skip.addAll(new Set<String>{'office','work'});
        if(d.mode=='Recovery' || d.mode=='Emergency')skip.addAll(new Set<String>{'activity','practice','project','learning','mobility'});
        if(d.mode=='Travel')skip.addAll(new Set<String>{'activity','mobility'});
        if(d.mode=='Emergency')skip.addAll(new Set<String>{'routine-review-spending','routine-enjoyable-activity','routine-spiritual-learning'});
        res.excluded.addAll(skip);
        for(Integer v:d.actions.values())M07Engine.check(v==0 || v==50 || v==100,'Actions must be 0, 50 or 100.');
        for(Integer v:d.ratings.values())M07Engine.check(v>=1 && v<=5,'Ratings must be 1 to 5.');
        skills();
        M07Engine.Rules r=ctx.rules;
        Map<String,Decimal> sc=res.scores;
        section='HEALTH';
        Map<String,Decimal> healthParts=new Map<String,Decimal>{
            'sleep'=>action('sleep'),'nutrition'=>action('routine-nutrition'),'hydration'=>action('routine-hydration'),
            'activity'=>best('activity',new List<String>{'routine-gym','routine-cardio','walking'}),
            'care'=>mean(new List<Decimal>{action('routine-bath'),action('routine-skincare')}),
            'hair'=>action('routine-haircare'),'mobility'=>best('mobility',new List<String>{'routine-yoga','routine-pranayama','routine-surya-namaskar'})};
        sc.put('HEALTH',weighted(r.health,healthParts));
        section='CAREER';
        Map<String,Decimal> workParts=new Map<String,Decimal>{'office'=>action('office'),'practice'=>progress.get('CAREER'),
            'project'=>action('project'),'learning'=>action('learning')};
        Boolean careerPending=incomplete.contains('CAREER');
        workParts.put('satisfaction',metric('work'));
        sc.put('CAREER',weighted(r.career,workParts));
        workParts.remove('satisfaction');
        sc.put('CAREER_ACTIONS',careerPending ? null : weighted(r.career,workParts));
        section='CREATIVITY';
        sc.put('CREATIVITY',mean(new List<Decimal>{action('routine-enjoyable-activity'),progress.get('CREATIVITY')}));
        sc.put('PERSONALITY',progress.get('PERSONALITY'));
        section='SPIRITUALITY';
        sc.put('SPIRITUALITY',mean(new List<Decimal>{action('routine-meditation'),action('routine-spiritual-learning'),action('routine-affirmations'),action('routine-gratitude')}));
        section='ECONOMIC';
        sc.put('ECONOMIC',action('routine-review-spending'));
        section='MENTAL';
        sc.put('CONTROL',control());
        Map<String,Decimal> mentalParts=new Map<String,Decimal>{'control'=>sc.get('CONTROL')};
        for(String k:new List<String>{'anxiety','overthinking','comparison','switching','energy','regulation'})mentalParts.put(k,metric(k));
        sc.put('MENTAL',weighted(r.mental,mentalParts));
        mentalParts.remove('control');
        section=null;
        if(d.ratings.containsKey('happiness'))sc.put('HAPPINESS',metric('happiness'));
        sc.put('MPDS',metric('mpds'));
        res.energy=d.ratings.get('energy');res.mpds=d.ratings.get('mpds');
        res.comparison=d.ratings.get('comparison');res.moneyStress=d.ratings.get('money-stress');
        for(String key:d.plannedTasks)if(!skip.contains(key))track(key,d.completedTasks.contains(key)?100:0);
        sc.put('EXECUTION',answered==0 ? null : (done/planned).setScale(2));
        sc.put('COVERAGE',planned==0 ? null : (100.0*answered/planned).setScale(2));
        sc.put('DISCIPLINE',mean(new List<Decimal>{sc.get('MPDS'),sc.get('EXECUTION')}));
        for(String k:incomplete)sc.put(k,null);
        Map<String,Decimal> forLife=sc.clone();
        forLife.put('MENTAL',weighted(r.mental,mentalParts));
        sc.put('LIFE',res.pending.isEmpty() ? weighted(r.life,forLife) : null);
    }
}
