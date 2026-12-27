public with sharing class M07Rank {
    public class Standing {
        public Integer xp, level, nextXP, remaining;
        public String rank, nextRank;
    }
    public static Standing calculate(Integer xp,M07Engine.Rules r){
        M07Engine.check(xp>=0 && r.levelStep>0,'Invalid rank inputs.');
        Standing status=new Standing();status.xp=xp;status.level=1+xp/r.levelStep;
        Integer prior=-1;
        for(M07Engine.Tier tier:r.ranks){
            M07Engine.check(tier.minXP>prior,'Rank thresholds must increase.');
            prior=tier.minXP;
            if(xp>=tier.minXP)status.rank=tier.name;
            else if(status.nextXP==null){
                status.nextXP=tier.minXP;status.nextRank=tier.name;status.remaining=tier.minXP-xp;
            }
        }
        M07Engine.check(status.rank!=null,'Missing starting rank.');
        if(status.nextXP==null)status.remaining=0;
        return status;
    }
}
