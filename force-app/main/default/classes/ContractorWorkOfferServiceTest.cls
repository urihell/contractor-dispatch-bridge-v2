@IsTest
private class ContractorWorkOfferServiceTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
    }

    private static Id getAccountId() {
        return [SELECT Id FROM Account LIMIT 1].Id;
    }

    private static Id getServiceAppointmentId() {
        return [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
    }

    @IsTest
    static void testCreateOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();

        Test.startTest();
        ContractorWorkOffer__c offer = ContractorWorkOfferService.createOffer(
            saId, accId, null, DateTime.now().addHours(4)
        );
        Test.stopTest();

        ContractorWorkOffer__c result = [
            SELECT Status__c, OfferVersion__c, ContractorAccount__c, ServiceAppointment__c
            FROM ContractorWorkOffer__c WHERE Id = :offer.Id
        ];
        System.assertEquals('Draft', result.Status__c, 'Offer should be in Draft status');
        System.assertEquals(1, result.OfferVersion__c, 'Version should be 1');
        System.assertEquals(accId, result.ContractorAccount__c);
        System.assertEquals(saId, result.ServiceAppointment__c);
    }

    @IsTest
    static void testSendOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Draft');

        Test.startTest();
        ContractorWorkOfferService.sendOffer(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c, OfferedAt__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Offered', result.Status__c);
        System.assertNotEquals(null, result.OfferedAt__c);
    }

    @IsTest
    static void testMarkViewed() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Offered');

        Test.startTest();
        ContractorWorkOfferService.markViewed(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c, LastContractorAction__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Viewed', result.Status__c);
        System.assertEquals('Viewed', result.LastContractorAction__c);
    }

    @IsTest
    static void testAcceptOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Viewed');

        Test.startTest();
        ContractorWorkOfferService.acceptOffer(offer.Id, null);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Accepted', result.Status__c);

        List<ContractorOfferResponse__c> responses = [
            SELECT ResponseType__c FROM ContractorOfferResponse__c WHERE ContractorWorkOffer__c = :offer.Id
        ];
        System.assertEquals(1, responses.size());
        System.assertEquals('Accept', responses[0].ResponseType__c);
    }

    @IsTest
    static void testDeclineOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Viewed');

        Test.startTest();
        ContractorWorkOfferService.declineOffer(offer.Id, 'NoCapacity', 'Fully booked this week');
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Declined', result.Status__c);

        ContractorOfferResponse__c resp = [
            SELECT DeclineReason__c, DeclineReasonDetail__c FROM ContractorOfferResponse__c
            WHERE ContractorWorkOffer__c = :offer.Id
        ];
        System.assertEquals('NoCapacity', resp.DeclineReason__c);
        System.assertEquals('Fully booked this week', resp.DeclineReasonDetail__c);
    }

    @IsTest
    static void testCounterPropose() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Viewed');

        DateTime counterStart = DateTime.now().addDays(2);
        DateTime counterEnd = DateTime.now().addDays(2).addHours(3);

        Test.startTest();
        ContractorWorkOfferService.counterPropose(offer.Id, counterStart, counterEnd, 'Crew B');
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('CounterProposed', result.Status__c);

        ContractorOfferResponse__c resp = [
            SELECT CounterProposedCrew__c FROM ContractorOfferResponse__c
            WHERE ContractorWorkOffer__c = :offer.Id
        ];
        System.assertEquals('Crew B', resp.CounterProposedCrew__c);
    }

    @IsTest
    static void testApproveCounter() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'CounterProposed');

        DateTime counterStart = DateTime.now().addDays(2);
        DateTime counterEnd = DateTime.now().addDays(2).addHours(3);
        ContractorOfferResponse__c resp = new ContractorOfferResponse__c(
            ContractorWorkOffer__c = offer.Id,
            ResponseType__c = 'Counter',
            RespondedAt__c = DateTime.now(),
            CounterProposedStart__c = counterStart,
            CounterProposedEnd__c = counterEnd
        );
        insert resp;

        Test.startTest();
        ContractorWorkOfferService.approveCounter(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [
            SELECT Status__c, ProposedStartTime__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id
        ];
        System.assertEquals('Accepted', result.Status__c);
    }

    @IsTest
    static void testRejectCounter() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'CounterProposed');

        Test.startTest();
        ContractorWorkOfferService.rejectCounter(offer.Id, 'Schedule conflict');
        Test.stopTest();

        ContractorWorkOffer__c result = [
            SELECT Status__c, OfferVersion__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id
        ];
        System.assertEquals('Offered', result.Status__c);
        System.assertEquals(2, result.OfferVersion__c);
    }

    @IsTest
    static void testExpireOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Offered');

        Test.startTest();
        ContractorWorkOfferService.expireOffer(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Expired', result.Status__c);
    }

    @IsTest
    static void testRerouteOffer() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Declined');

        Account newAcc = new Account(Name = 'New Contractor Co');
        insert newAcc;

        ServiceResource sr = new ServiceResource(
            Name = 'New Tech',
            RelatedRecordId = UserInfo.getUserId(),
            AccountId = newAcc.Id,
            IsActive = true,
            ResourceType = 'T'
        );
        insert sr;

        Test.startTest();
        ContractorWorkOffer__c newOffer = ContractorWorkOfferService.rerouteOffer(offer.Id, sr.Id);
        Test.stopTest();

        System.assertNotEquals(null, newOffer.Id);
        ContractorWorkOffer__c result = [
            SELECT ContractorAccount__c, Status__c FROM ContractorWorkOffer__c WHERE Id = :newOffer.Id
        ];
        System.assertEquals(newAcc.Id, result.ContractorAccount__c);
        System.assertEquals('Draft', result.Status__c);
    }

    @IsTest
    static void testInvalidTransition() {
        Id saId = getServiceAppointmentId();
        Id accId = getAccountId();
        ContractorWorkOffer__c offer = ContractorDispatchTestDataFactory.createOffer(saId, accId, 'Draft');

        try {
            Test.startTest();
            ContractorWorkOfferService.acceptOffer(offer.Id, null);
            Test.stopTest();
            System.assert(false, 'Should have thrown ContractorDispatchException');
        } catch (ContractorDispatchException e) {
            System.assert(e.getMessage().contains('Invalid status transition'));
        }
    }

    @IsTest
    static void testOfferNotFound() {
        try {
            Test.startTest();
            ContractorWorkOfferService.sendOffer(UserInfo.getUserId());
            Test.stopTest();
            System.assert(false, 'Should have thrown ContractorDispatchException');
        } catch (ContractorDispatchException e) {
            System.assert(e.getMessage().contains('Work offer not found'));
        }
    }
}
