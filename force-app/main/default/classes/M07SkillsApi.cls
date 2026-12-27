@RestResource(urlMapping='/mark07/v1/skills/*')
global with sharing class M07SkillsApi {
    @HttpGet global static void handleGet(){M07Api.run('skills');}
    @HttpPost global static void handlePost(){M07Api.run('skills');}
    @HttpPatch global static void handlePatch(){M07Api.run('skills');}
}
