@RestResource(urlMapping='/mark07/v1/tasks/*')
global with sharing class M07TasksApi {
    @HttpGet global static void handleGet(){M07Api.run('tasks');}
    @HttpPost global static void handlePost(){M07Api.run('tasks');}
    @HttpPatch global static void handlePatch(){M07Api.run('tasks');}
    @HttpDelete global static void handleDelete(){M07Api.run('tasks');}
}
