public with sharing class M07Xp {
    public static void award(M07Engine.Day d,M07Engine.Context ctx,M07Engine.Result res){
        M07Engine.Rules r=ctx.rules;
        Integer budget=0;
        for(Integer cap:r.caps.values()){M07Engine.check(cap>=0,'Negative XP cap.');budget+=cap;}
        M07Engine.check(budget==100,'XP caps must total 100.');
        for(String cat:r.caps.keySet()){
            Integer cap=r.caps.get(cat);
            Decimal pct=res.scores.get(cat=='CAREER'?'CAREER_ACTIONS':cat);
            Integer points=pct==null ? 0 : (pct*cap/100).intValue();
            if(cat=='TASKS')points=Math.min(cap,d.completedTasks.size()*r.taskPoints);
            if(cat=='REFLECTION')points=(d.recorded ? cap/2 : 0)+(d.reflected ? cap-cap/2 : 0);
            res.categoryXP.put(cat,points);
        }
        Map<String,Integer> totals=new Map<String,Integer>();
        for(String k:res.practice.keySet()){
            String cat=ctx.skills.get(k).category;
            Integer amount=Math.min(r.practiceCap,(res.practice.get(k)/r.practiceBlock)*r.practicePoints);
            res.skillXP.put(k,amount);
            totals.put(cat,(totals.containsKey(cat)?totals.get(cat):0)+amount);
        }
        // Practice and its category share the same character budget.
        for(String cat:totals.keySet())if(r.caps.containsKey(cat)){
            res.categoryXP.put(cat,Math.min(r.caps.get(cat),Math.max(totals.get(cat),res.categoryXP.get(cat))));
        }
        for(Integer value:res.categoryXP.values())res.xp+=value;
    }
    public static Integer reconcile(Integer lifetime,Integer previousDay,Integer replacement){
        M07Engine.check(previousDay>=0 && lifetime>=previousDay && replacement>=0 && replacement<=100,'Invalid XP history.');
        return lifetime-previousDay+replacement;
    }
}
