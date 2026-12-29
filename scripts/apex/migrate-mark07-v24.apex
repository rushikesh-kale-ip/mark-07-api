
 // Run once as the linked profile owner with admin access.
 // A failed assertion rolls back the transaction.
 // No legacy records are deleted.

Mark07_Profile__c p = M07Api.profile(true);
Id pid = p.Id;

Mark07_Profile__c target = [
    SELECT Mastery_JSON__c, Awards_JSON__c, Cumulative_Savings__c
    FROM Mark07_Profile__c
    WHERE Id = :pid
];

System.assert(
    target.Mastery_JSON__c == null &&
    target.Awards_JSON__c == null &&
    target.Cumulative_Savings__c == null,
    'Target already initialized'
);

System.assertEquals(
    0,
    [SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c = :pid],
    'Target actions must be empty'
);

Map<String, Schema.SObjectType> objects = Schema.getGlobalDescribe();

Map<String, Schema.SObjectField> targetFields =
    Mark07_Action__c.SObjectType.getDescribe().fields.getMap();

List<Mark07_Action__c> actions = new List<Mark07_Action__c>();

// 1. Migrate tasks and configuration.

for (String module : new List<String>{'tasks', 'config'}) {

    String source = module == 'tasks'
        ? 'Mark07_Task__c'
        : 'Mark07_Config__c';

    Map<String, Schema.SObjectField> sourceFields =
        objects.get(source).getDescribe().fields.getMap();

    List<String> validFields = new List<String>();

    for (String fieldName : M07Catalog.FIELDS.get(module).split(',')) {

        String f = fieldName.trim();

        if (f == 'Id' || f == 'Profile__c') {
            continue;
        }

        if (sourceFields.containsKey(f) &&
            targetFields.containsKey(f)) {

            validFields.add(f);

        } else {
            System.debug('Skipped field: ' + source + '.' + f);
        }
    }

    System.assert(validFields.contains('External_Key__c'),
        'Missing external key on ' + source);

    if (module == 'config') {
        System.assert(validFields.contains('Type__c'),
            'Missing configuration type');
    }

    String cols = String.join(validFields, ',');

    for (SObject raw : Database.query(
        'SELECT ' + cols +
        ' FROM ' + source +
        ' WHERE Profile__c = :pid'
    )) {

        if (module == 'config' &&
            raw.get('Type__c') == 'Notification Rule') {
            continue;
        }

        Mark07_Action__c a =
            new Mark07_Action__c(Profile__c = pid);

        for (String f : validFields) {
            a.put(f, raw.get(f));
        }

        if (module == 'tasks') {
            a.Type__c = 'Task';
        }

        actions.add(a);
    }
}

M07Activity.migrating = true;

try {
    if (!actions.isEmpty()) {
        insert actions;
    }
} finally {
    M07Activity.migrating = false;
}

// 2. Migrate lifetime progression and achievements.

for (String module : new List<String>{'progress', 'rewards'}) {

    String source = module == 'progress'
        ? 'Mark07_Progression__c'
        : 'Mark07_Achievement__c';

    Map<String, Schema.SObjectField> sourceFields =
        objects.get(source).getDescribe().fields.getMap();

    List<String> validFields = new List<String>();

    for (String fieldName : M07Catalog.FIELDS.get(module).split(',')) {

        String f = fieldName.trim();

        System.assert(
            sourceFields.containsKey(f),
            'Missing lifetime field: ' + source + '.' + f
        );

        validFields.add(f);
    }

    List<M07Lifetime.Entry> rows =
        new List<M07Lifetime.Entry>();

    Set<String> identities = new Set<String>();

    for (SObject item : Database.query(
        'SELECT ' + String.join(validFields, ',') +
        ' FROM ' + source +
        ' WHERE Profile__c = :pid ORDER BY CreatedDate'
    )) {

        M07Lifetime.Entry e =
            M07Lifetime.fromFields(item.getPopulatedFieldsAsMap());

        System.assert(
            module == 'progress'
                ? String.isNotBlank(e.vScope) &&
                  String.isNotBlank(e.vSubjectKey)
                : String.isNotBlank(e.vRuleKey),
            'Missing lifetime identity'
        );

        System.assert(
            identities.add(
                module == 'progress'
                    ? e.vScope + '|' + e.vSubjectKey
                    : e.vRuleKey
            ),
            'Duplicate lifetime identity'
        );

        rows.add(e);
    }

    if (module == 'progress') {
        M07Lifetime.mergeProgress(pid, rows);
    } else {
        M07Lifetime.mergeAwards(pid, rows);
    }

    System.assertEquals(
        rows.size(),
        module == 'progress'
            ? M07Lifetime.progress(pid).size()
            : M07Lifetime.awards(pid).size()
    );
}

// 3. Migrate cumulative savings.

AggregateResult savings = [
    SELECT SUM(Saved_Amount__c) total
    FROM Mark07_History__c
    WHERE Profile__c = :pid
];

Decimal total = (Decimal) savings.get('total');

update new Mark07_Profile__c(
    Id = pid,
    Cumulative_Savings__c = total == null ? 0 : total
);

// 4. Verify migration.

System.assertEquals(
    actions.size(),
    [SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c = :pid]
);

System.debug('Migrated actions and definitions: ' + actions.size());
System.debug('MARK 07 V2.4 migration completed successfully.');
