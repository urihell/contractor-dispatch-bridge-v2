public with sharing class ContractorDispatchSetupService {
    public static Map<String, Object> getSetupHealthStatus() {
        Map<String, Object> status = new Map<String, Object>();

        Boolean hasExpirationJob = ![
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Contractor Offer Expiration%'
            LIMIT 1
        ].isEmpty();
        Boolean hasPerformanceJob = ![
            SELECT Id
            FROM CronTrigger
            WHERE CronJobDetail.Name LIKE 'Contractor Performance Snapshots%'
            LIMIT 1
        ].isEmpty();

        status.put('hasOfferExpirationSchedule', hasExpirationJob);
        status.put('hasPerformanceSnapshotSchedule', hasPerformanceJob);
        status.put('cdcReminder', 'Enable CDC for ContractorWorkOffer__c in Setup > Change Data Capture.');
        status.put('isHealthy', hasExpirationJob && hasPerformanceJob);
        return status;
    }
}
