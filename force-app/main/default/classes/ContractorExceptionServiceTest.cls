@IsTest
private class ContractorExceptionServiceTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
    }

    @IsTest
    static void testCreateException() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;
        Id saId = [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Viewed');

        Test.startTest();
        ContractorException__c exc = ContractorExceptionService.createException(
            offer.Id, saId, 'Parts', 'High', '4h delay expected'
        );
        Test.stopTest();

        System.assertNotEquals(null, exc.Id);
        ContractorException__c result = [
            SELECT ExceptionType__c, Severity__c, BlockerStatus__c, SLAImpact__c
            FROM ContractorException__c WHERE Id = :exc.Id
        ];
        System.assertEquals('Parts', result.ExceptionType__c);
        System.assertEquals('High', result.Severity__c);
        System.assertEquals('Active', result.BlockerStatus__c);

        ContractorWorkOffer__c updatedOffer = [
            SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id
        ];
        System.assertEquals('ExceptionRaised', updatedOffer.Status__c);
    }

    @IsTest
    static void testResolveException() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;
        Id saId = [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Offered');
        ContractorException__c exc = ContractorDispatchTestDataFactory.createException(offer.Id, saId);

        Test.startTest();
        ContractorExceptionService.resolveException(exc.Id, 'Parts ordered and received');
        Test.stopTest();

        ContractorException__c result = [
            SELECT BlockerStatus__c, ResolutionNotes__c, ResolvedAt__c
            FROM ContractorException__c WHERE Id = :exc.Id
        ];
        System.assertEquals('Resolved', result.BlockerStatus__c);
        System.assertEquals('Parts ordered and received', result.ResolutionNotes__c);
        System.assertNotEquals(null, result.ResolvedAt__c);
    }

    @IsTest
    static void testEscalateException() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;
        Id saId = [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Offered');
        ContractorException__c exc = ContractorDispatchTestDataFactory.createException(offer.Id, saId);

        Test.startTest();
        ContractorExceptionService.escalateException(exc.Id);
        Test.stopTest();

        ContractorException__c result = [
            SELECT BlockerStatus__c FROM ContractorException__c WHERE Id = :exc.Id
        ];
        System.assertEquals('Escalated', result.BlockerStatus__c);
    }

    @IsTest
    static void testGetActiveExceptions() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;
        Id saId = [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Offered');
        ContractorDispatchTestDataFactory.createException(offer.Id, saId);

        ContractorException__c resolved = new ContractorException__c(
            ContractorWorkOffer__c = offer.Id,
            ServiceAppointment__c = saId,
            ExceptionType__c = 'Access',
            Severity__c = 'Low',
            BlockerStatus__c = 'Resolved'
        );
        insert resolved;

        Test.startTest();
        List<ContractorException__c> active = ContractorExceptionService.getActiveExceptions(offer.Id);
        Test.stopTest();

        System.assertEquals(1, active.size(), 'Should only return active exceptions');
        System.assertEquals('Parts', active[0].ExceptionType__c);
    }
}
