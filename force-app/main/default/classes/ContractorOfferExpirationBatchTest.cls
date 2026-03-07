@IsTest
private class ContractorOfferExpirationBatchTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);

        // Create an offer that is past its respond-by deadline
        ContractorWorkOffer__c expiredOffer = new ContractorWorkOffer__c(
            ServiceAppointment__c = sa.Id,
            ContractorAccount__c = acc.Id,
            Status__c = 'Offered',
            OfferVersion__c = 1,
            OfferedAt__c = DateTime.now().addHours(-8),
            RespondBy__c = DateTime.now().addHours(-1),
            ProposedStartTime__c = DateTime.now().addDays(1),
            ProposedEndTime__c = DateTime.now().addDays(1).addHours(2)
        );
        insert expiredOffer;

        // Create a second offer that is still within deadline (should NOT expire)
        ContractorWorkOffer__c activeOffer = new ContractorWorkOffer__c(
            ServiceAppointment__c = sa.Id,
            ContractorAccount__c = acc.Id,
            Status__c = 'Viewed',
            OfferVersion__c = 1,
            OfferedAt__c = DateTime.now(),
            RespondBy__c = DateTime.now().addHours(4),
            ProposedStartTime__c = DateTime.now().addDays(2),
            ProposedEndTime__c = DateTime.now().addDays(2).addHours(2)
        );
        insert activeOffer;
    }

    @IsTest
    static void testBatchExpiresOverdueOffers() {
        Test.startTest();
        Database.executeBatch(new ContractorOfferExpirationBatch(), 200);
        Test.stopTest();

        List<ContractorWorkOffer__c> expired = [
            SELECT Id, Status__c FROM ContractorWorkOffer__c WHERE Status__c = 'Expired'
        ];
        System.assertEquals(1, expired.size(), 'Should expire exactly 1 overdue offer');

        List<ContractorWorkOffer__c> stillActive = [
            SELECT Id, Status__c FROM ContractorWorkOffer__c WHERE Status__c = 'Viewed'
        ];
        System.assertEquals(1, stillActive.size(), 'Offer within deadline should remain active');
    }

    @IsTest
    static void testSchedulableExecutesTriggersBatch() {
        Test.startTest();
        String jobId = System.schedule(
            'Test Expiration Batch',
            '0 0 * * * ?',
            new ContractorOfferExpirationBatch()
        );
        Test.stopTest();

        System.assertNotEquals(null, jobId, 'Scheduled job should be created');
    }
}
