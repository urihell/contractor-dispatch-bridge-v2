@IsTest
private class ContractorFSLSchedulingServiceTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
        ContractorDispatchTestDataFactory.createOffer(sa.Id, acc.Id, 'Accepted');
    }

    private static ContractorWorkOffer__c getTestOffer() {
        return [
            SELECT Id, Status__c, ServiceAppointment__c, ProposedServiceResource__c,
                   ProposedStartTime__c, ProposedEndTime__c
            FROM ContractorWorkOffer__c LIMIT 1
        ];
    }

    @IsTest
    static void testScheduleInFSLWithoutResource() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        ContractorFSLSchedulingService.scheduleInFSL(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('ScheduledInFSL', result.Status__c);

        ServiceAppointment sa = [SELECT Status, SchedStartTime, SchedEndTime FROM ServiceAppointment WHERE Id = :offer.ServiceAppointment__c];
        System.assertEquals('Scheduled', sa.Status);
        System.assertNotEquals(null, sa.SchedStartTime);
        System.assertNotEquals(null, sa.SchedEndTime);
    }

    @IsTest
    static void testScheduleInFSLWithResource() {
        ContractorWorkOffer__c offer = getTestOffer();

        ServiceResource sr = ContractorDispatchTestDataFactory.createServiceResource(UserInfo.getUserId());

        // FSL validation requires ServiceResource to be a ServiceTerritoryMember
        OperatingHours oh = ContractorDispatchTestDataFactory.createOperatingHours();
        ServiceTerritory st = ContractorDispatchTestDataFactory.createServiceTerritory(oh.Id);
        ServiceTerritoryMember stm = new ServiceTerritoryMember(
            ServiceTerritoryId = st.Id,
            ServiceResourceId = sr.Id,
            EffectiveStartDate = DateTime.now().addDays(-1)
        );
        insert stm;

        offer.ProposedServiceResource__c = sr.Id;
        update offer;

        Test.startTest();
        ContractorFSLSchedulingService.scheduleInFSL(offer.Id);
        Test.stopTest();

        List<AssignedResource> ars = [
            SELECT Id FROM AssignedResource
            WHERE ServiceAppointmentId = :offer.ServiceAppointment__c
            AND ServiceResourceId = :sr.Id
        ];
        System.assertEquals(1, ars.size(), 'Should create an AssignedResource');

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('ScheduledInFSL', result.Status__c);
    }

    @IsTest
    static void testScheduleInFSLRejectsNonAccepted() {
        ContractorWorkOffer__c offer = getTestOffer();
        offer.Status__c = 'Offered';
        update offer;

        Boolean exceptionThrown = false;
        Test.startTest();
        try {
            ContractorFSLSchedulingService.scheduleInFSL(offer.Id);
        } catch (ContractorDispatchException e) {
            exceptionThrown = true;
            System.assert(e.getMessage().contains('Accepted'), 'Error should mention Accepted status');
        }
        Test.stopTest();

        System.assert(exceptionThrown, 'Should throw exception for non-Accepted offer');
    }
}
