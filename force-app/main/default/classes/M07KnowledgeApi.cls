@RestResource(urlMapping='/mark07/v1/knowledge/*')
global with sharing class M07KnowledgeApi {
    @HttpGet global static void handleGet(){M07Api.run('knowledge');}
    @HttpPost global static void handlePost(){M07Api.run('knowledge');}
    @HttpPatch global static void handlePatch(){M07Api.run('knowledge');}
    @HttpDelete global static void handleDelete(){M07Api.run('knowledge');}
}
