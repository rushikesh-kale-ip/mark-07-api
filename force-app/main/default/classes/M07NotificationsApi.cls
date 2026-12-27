@RestResource(urlMapping='/mark07/v1/notifications/*')
global with sharing class M07NotificationsApi {
    @HttpGet global static void handleGet(){M07Api.run('notifications');}
    @HttpDelete global static void handleDelete(){M07Api.run('notifications');}
}
