@IsTest
private class ContractorPerformanceBatchTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
        ContractorDispatchTestDataFactory.createOffer(sa.Id, acc.Id, 'Accepted');
    }

    @IsTest
    static void testBatchGeneratesSnapshots() {
        Test.startTest();
        Database.executeBatch(new ContractorPerformanceBatch(), 10);
        Test.stopTest();

        List<ContractorPerformanceSnapshot__c> snapshots = [
            SELECT Id, ContractorAccount__c, AcceptanceRate__c, TotalOffersInPeriod__c
            FROM ContractorPerformanceSnapshot__c
        ];
        System.assertEquals(1, snapshots.size(), 'Should generate exactly 1 snapshot');
        System.assert(snapshots[0].TotalOffersInPeriod__c >= 1, 'Should count at least 1 offer');
    }

    @IsTest
    static void testBatchWithCustomPeriod() {
        Test.startTest();
        Database.executeBatch(
            new ContractorPerformanceBatch(Date.today().addDays(-7), Date.today()),
            10
        );
        Test.stopTest();

        List<ContractorPerformanceSnapshot__c> snapshots = [
            SELECT Id FROM ContractorPerformanceSnapshot__c
        ];
        System.assertEquals(1, snapshots.size(), 'Should generate snapshot for custom period');
    }

    @IsTest
    static void testSchedulableExecutesTriggersBatch() {
        Test.startTest();
        String jobId = System.schedule(
            'Test Performance Batch',
            '0 0 2 * * ?',
            new ContractorPerformanceBatch()
        );
        Test.stopTest();

        System.assertNotEquals(null, jobId, 'Scheduled job should be created');
    }
}
