public with sharing class M07V2Inputs {
    // Exact input codes from the React six-form dictionary. Display labels do not change codes.
    private static final String SCHEMA_JSON =
        '{"health":{"dayType":{"type":"select","options":["Normal","Weekend","Holiday","Recovery","Travel","Emergency","Custom"]},"sleepQuality":{"type":"rating","choices":[1,2,3,4,5]},"bedtime":{"type":"time"},"wakeTime":{"type":"time"},"morningEnergy":{"type":"rating","choices":[1,2,3,4,5]},"skin":{"type":"rating","choices":[1,3,5]},"hair":{"type":"rating","choices":[1,3,5]},"body":{"type":"rating","choices":[1,3,5]},"oral":{"type":"rating","choices":[1,3,5]},"badFood":{"type":"rating","choices":[1,3,5]},"goodFood":{"type":"rating","choices":[1,2,3,4,5]},"water":{"type":"rating","choices":[1,3,5]},"gym":{"type":"rating","choices":[1,2,3,4,5,"NA"]},"pranayama":{"type":"rating","choices":[1,3,5]},"yoga":{"type":"rating","choices":[1,3,5,"NA"]},"surya":{"type":"rating","choices":[1,3,5,"NA"]},"cardi' +
        'o":{"type":"rating","choices":[1,3,5,"NA"]},"meditation":{"type":"rating","choices":[1,3,5]},"outdoor":{"type":"select","options":["Yes","NA"]}},"career":{"office":{"type":"rating","choices":[1,2,3,4,5,"NA"]},"grind":{"type":"rating","choices":[1,3,5]},"topic":{"type":"select","options":["DSA","System design","Technical learning","AI"],"parent":"grind"},"sideHustle":{"type":"rating","choices":[1,3,5]}},"wellness":{"creative":{"type":"rating","choices":[1,3,5]},"learning":{"type":"rating","choices":[1,3,5]},"skill":{"type":"skill","options":null,"parent":"learning"},"entertainment":{"type":"rating","choices":[1,2,3,4,5]},"spiritual":{"type":"rating","choices":[1,2,3,4,5]},"mpds":{"type":"rating","choices":[1,2,3,4,5]},"switching":{"type":"rating","choices":[1,3,5]},"timeManagement":{"type":' +
        '"rating","choices":[1,3,5]},"spontaneous":{"type":"select","options":["Yes","No"]}},"mental":{"emotions":{"type":"multi","options":["Happiness","Excitement","Peace","Satisfaction","Gratitude","Confidence","Hope","Anxiety","Fear","Sadness","Anger","Envy","Jealousy","Frustration","Guilt","Shame","Loneliness","Boredom","Numbness"]},"emotionIntensity":{"type":"rating","choices":[1,2,3,4,5]},"patterns":{"type":"multi","options":["Past rumination","Future worry","Result attachment","Social comparison","Overthinking","Catastrophizing","Self-criticism","Mind-wandering"]},"thoughtIntensity":{"type":"rating","choices":[1,2,3,4,5]},"behaviours":{"type":"multi","options":["Excessive scrolling","Procrastination","Impulsive spending","Unwanted habits","Avoidance"]},"description":{"type":"textarea"},"goo' +
        'dFeeling":{"type":"rating","choices":[1,3,5]},"badFeeling":{"type":"rating","choices":[1,3,5]}},"finance":{"saved":{"type":"money"},"impulse":{"type":"rating","choices":[1,3,5]}},"reflection":{"dayMode":{"type":"select","options":["Flow and Peak","Grind and Burnout","Restless and Untapped","Drained and pushing","Stuck and Guilty","Recharge and Enjoy","Recovery and Low"]},"friction":{"type":"multi","options":["Dopamine trap","Comparison spiral","Procrastination","Overcommitted","Deep Focus","Social fun","Physically drained"],"limit":3},"thoughts":{"type":"textarea"},"next":{"type":"textarea"},"effort":{"type":"rating","choices":[20,40,60,80,100]},"outcome":{"type":"rating","choices":[20,40,60,80,100]},"reaction":{"type":"rating","choices":[1,3,5]}}}';
    public static Map<String,Object> dictionary(){return (Map<String,Object>)JSON.deserializeUntyped(SCHEMA_JSON);}
    public static Map<String,Object> objectMap(Object v){
        M07Api.require(v instanceof Map<String,Object>,'Expected JSON object');
        return (Map<String,Object>)v;
    }
    public static Decimal numberValue(Object v){
        M07Api.require(v instanceof Integer || v instanceof Long || v instanceof Decimal || v instanceof Double,'Expected a number');
        return Decimal.valueOf(String.valueOf(v));
    }
    public static Decimal readNumber(Object v){return v==null || v instanceof String?null:numberValue(v);}
    public static List<String> strings(Object v){
        if(v instanceof List<String>)return (List<String>)v;
        List<String> out=new List<String>();
        if(v!=null)for(Object item:(List<Object>)v)out.add((String)item);
        return out;
    }
    public static Map<String,Object> section(Map<String,Object> inputs,String keyValue){
        return inputs.containsKey(keyValue)?objectMap(inputs.get(keyValue)):new Map<String,Object>();
    }
    public static Boolean applicable(Map<String,Object> def,Map<String,Object> values){
        String parent=(String)def.get('parent');
        if(parent==null)return true;
        Decimal n=readNumber(values.get(parent));return n==3||n==5;
    }
    public static Map<String,Object> clean(String sectionKey,Map<String,Object> raw){
        // Independent non-scoring journal section. Do not add it to the six-form score dictionary.
        if(sectionKey=='timeLog'){
            M07Api.require(raw.keySet()==new Set<String>{'text'} && raw.get('text') instanceof String,'Expected time log text');
            String valueText=(String)raw.get('text');
            validateTimeLog(valueText);
            return new Map<String,Object>{'text'=>valueText};
        }
        Map<String,Object> schema=dictionary();
        M07Api.require(schema.containsKey(sectionKey),'Unknown section');
        Map<String,Object> defs=objectMap(schema.get(sectionKey));
        Map<String,Object> out=new Map<String,Object>();
        for(String k:raw.keySet()){
            M07Api.require(defs.containsKey(k),'Unknown input: '+k);
            Object val=raw.get(k);
            if(val==null)continue;
            Map<String,Object> def=objectMap(defs.get(k));
            String kind=(String)def.get('type');
            if(kind=='rating'){
                Boolean ok=false;
                for(Object choice:(List<Object>)def.get('choices')){
                    if(choice instanceof String) {if(val instanceof String && (String)val==(String)choice)ok=true;}
                    else if(!(val instanceof String)&&numberValue(val)==numberValue(choice))ok=true;
                }
                M07Api.require(ok,'Invalid rating: '+k);out.put(k,val);
            }else if(kind=='multi'){
                M07Api.require(val instanceof List<Object>,'Expected selection list: '+k);
                Set<String> uniqueValues=new Set<String>();
                List<String> choices=strings(def.get('options'));
                List<Object> entries=(List<Object>)val;
                List<String> selected=new List<String>();
                for(Object item:entries){
                    M07Api.require(item instanceof String && choices.contains((String)item),'Invalid selection: '+k);
                    if(uniqueValues.add((String)item))selected.add((String)item);
                }
                if(def.get('limit')!=null)M07Api.require(selected.size()<=numberValue(def.get('limit')),'Too many selections: '+k);
                out.put(k,selected);
            }else if(kind=='money'){
                Decimal money=numberValue(val);
                M07Api.require(money>=0 && money<=99999999999999.99 && money.setScale(2)==money,'Invalid savings amount');
                out.put(k,money);
            }else {
                M07Api.require(val instanceof String,'Expected text: '+k);
                String valueText=(String)val;
                if(String.isBlank(valueText))continue;
                if(kind=='select')M07Api.require(strings(def.get('options')).contains(valueText),'Invalid choice: '+k);
                if(kind=='time')M07Api.require(Pattern.matches('([01][0-9]|2[0-3]):[0-5][0-9]',valueText),'Expected HH:mm: '+k);
                if(kind=='textarea')M07Api.require(valueText.length()<=4000,'Text too long: '+k);
                if(kind=='skill')M07Api.require(valueText.length()<=100,'Invalid skill key');
                out.put(k,valueText);
            }
        }
        for(String k:defs.keySet())if(!applicable(objectMap(defs.get(k)),out))out.remove(k);
        if(sectionKey=='health' && readNumber(out.get('sleepQuality'))!=1 && out.containsKey('bedtime') && out.get('bedtime')==out.get('wakeTime'))
            M07Api.require(false,'Bedtime and wake-up time cannot be equal unless no sleep is reported');
        return out;
    }
    public static void validateTimeLog(String valueText){
        if(valueText==null||valueText.length()==0)return;
        M07Api.require(valueText.length()<=8192,'Time log exceeds 8192 characters');
        List<String> hours=new List<String>{'06','09','12','15','18','21','00','03','06'};
        Integer offset=0,previous=-1;
        while(offset<valueText.length()){
            M07Api.require(valueText.length()>=offset+6 && valueText.substring(offset,offset+2)=='&&' && valueText.substring(offset+4,offset+6)=='&&','Invalid time block start');
            String startHour=valueText.substring(offset+2,offset+4);
            Integer slot=hours.indexOf(startHour);
            M07Api.require(slot>=0 && slot<8 && slot>previous,'Time blocks must be unique and ordered');
            String endMarker='&&'+hours[slot+1]+'&&';
            Integer endAt=valueText.indexOf(endMarker,offset+6);
            M07Api.require(endAt>=offset+6,'Missing time block end');
            String note=valueText.substring(offset+6,endAt);
            M07Api.require(!String.isBlank(note) && note.length()<=1000 && !Pattern.compile('&&[0-9]{2}&&').matcher(note).find(),'Invalid time block note (maximum 1000 characters)');
            offset=endAt+6;previous=slot;
        }
    }
    // Required slots for a finalized section and the coverage denominator.
    public static Boolean needs(String sectionKey,String k,Map<String,Object> def,Map<String,Object> values){
        if(def.get('type')=='textarea'||k=='saved')return false;
        if(!applicable(def,values))return false;
        if((k=='bedtime'||k=='wakeTime')&&readNumber(values.get('sleepQuality'))==1)return false;
        if(k=='thoughtIntensity'&&values.containsKey('patterns')&&strings(values.get('patterns')).isEmpty())return false;
        if(k=='emotionIntensity'&&values.containsKey('emotions')&&strings(values.get('emotions')).isEmpty())return false;
        return true;
    }
    public static Boolean complete(String keyValue,Map<String,Object> values,Map<String,Object> defs){
        if(values.isEmpty())return false;
        for(String k:defs.keySet())if(needs(keyValue,k,objectMap(defs.get(k)),values)){
            if(!values.containsKey(k)||values.get(k)==null)return false;
            if(k=='friction'&&strings(values.get(k)).isEmpty())return false;
        }
        return true;
    }
}
