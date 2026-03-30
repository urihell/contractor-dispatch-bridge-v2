@IsTest
private class ContractorOfferControllerTest {

    @TestSetup
    static void setupTestData() {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Contractor_Dispatch_Bridge_Admin' LIMIT 1];
        List<PermissionSetAssignment> existing = [SELECT Id FROM PermissionSetAssignment WHERE PermissionSetId = :ps.Id AND AssigneeId = :UserInfo.getUserId()];
        if (existing.isEmpty()) {
            System.runAs(new User(Id = UserInfo.getUserId())) {
                insert new PermissionSetAssignment(PermissionSetId = ps.Id, AssigneeId = UserInfo.getUserId());
            }
        }

        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        ServiceResource currentUserResource = new ServiceResource(
            Name = 'Current User Contractor Resource',
            RelatedRecordId = UserInfo.getUserId(),
            AccountId = acc.Id,
            IsActive = true,
            ResourceType = 'T'
        );
        insert currentUserResource;
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
        ContractorDispatchTestDataFactory.createOffer(sa.Id, acc.Id, 'Viewed');
    }

    private static ContractorWorkOffer__c getTestOffer() {
        return [SELECT Id, ServiceAppointment__c, ContractorAccount__c FROM ContractorWorkOffer__c LIMIT 1];
    }

    @IsTest
    static void testGetOfferDetails() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        ContractorWorkOffer__c result = ContractorOfferController.getOfferDetails(offer.Id);
        Test.stopTest();

        System.assertNotEquals(null, result);
        System.assertEquals(offer.Id, result.Id);
    }

    @IsTest
    static void testGetOffersForServiceAppointment() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        List<ContractorWorkOffer__c> results = ContractorOfferController.getOffersForServiceAppointment(
            offer.ServiceAppointment__c
        );
        Test.stopTest();

        System.assertEquals(1, results.size());
    }

    @IsTest
    static void testGetOffersForContractor() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        List<ContractorWorkOffer__c> results = ContractorOfferController.getOffersForContractor(
            offer.ContractorAccount__c
        );
        Test.stopTest();

        System.assertEquals(1, results.size());
    }

    @IsTest
    static void testGetOffersForContractorRejectsMismatchedAccount() {
        Account other = new Account(Name = 'Unauthorized Contractor');
        insert other;

        Boolean didThrow = false;
        Test.startTest();
        try {
            ContractorOfferController.getOffersForContractor(other.Id);
        } catch (AuraHandledException e) {
            didThrow = true;
        }
        Test.stopTest();
        System.assertEquals(true, didThrow, 'Expected unauthorized access to be blocked');
    }

    @IsTest
    static void testGetOfferWithJobPack() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        Map<String, Object> jobPack = ContractorOfferController.getOfferWithJobPack(offer.Id);
        Test.stopTest();

        System.assertNotEquals(null, jobPack);
        System.assert(jobPack.containsKey('offer'));
        System.assert(jobPack.containsKey('serviceAppointment'));
    }

    @IsTest
    static void testSubmitAcceptResponse() {
        ContractorWorkOffer__c offer = getTestOffer();

        ServiceAppointment sa = [SELECT Id, EarliestStartTime, DueDate FROM ServiceAppointment WHERE Id = :offer.ServiceAppointment__c];
        sa.SchedStartTime = sa.EarliestStartTime;
        sa.SchedEndTime = sa.DueDate;
        sa.Status = 'Scheduled';
        update sa;

        Test.startTest();
        ContractorOfferController.submitResponse(offer.Id, 'Accept', null, null, null, null, null);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Accepted', result.Status__c);
    }

    @IsTest
    static void testSubmitDeclineResponse() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        ContractorOfferController.submitResponse(
            offer.Id, 'Decline', null, null, null, 'NoCapacity', 'Fully booked'
        );
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Declined', result.Status__c);
    }

    @IsTest
    static void testSubmitCounterResponse() {
        ContractorWorkOffer__c offer = getTestOffer();
        DateTime counterStart = DateTime.now().addDays(2);
        DateTime counterEnd = DateTime.now().addDays(2).addHours(3);

        Test.startTest();
        ContractorOfferController.submitResponse(
            offer.Id, 'Counter', counterStart, counterEnd, 'Crew C', null, null
        );
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('CounterProposed', result.Status__c);
    }

    @IsTest
    static void testApproveCounterProposal() {
        ContractorWorkOffer__c offer = getTestOffer();

        ServiceAppointment sa = [SELECT Id, EarliestStartTime, DueDate FROM ServiceAppointment WHERE Id = :offer.ServiceAppointment__c];
        sa.SchedStartTime = sa.EarliestStartTime;
        sa.SchedEndTime = sa.DueDate;
        sa.Status = 'Scheduled';
        update sa;

        offer.Status__c = 'CounterProposed';
        offer.CounterProposedStart__c = DateTime.now().addDays(2);
        offer.CounterProposedEnd__c = DateTime.now().addDays(2).addHours(3);
        update offer;

        Test.startTest();
        ContractorOfferController.approveCounterProposal(offer.Id);
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Accepted', result.Status__c);
    }

    @IsTest
    static void testRejectCounterProposal() {
        ContractorWorkOffer__c offer = getTestOffer();
        offer.Status__c = 'CounterProposed';
        update offer;

        Test.startTest();
        ContractorOfferController.rejectCounterProposal(offer.Id, 'Schedule conflict');
        Test.stopTest();

        ContractorWorkOffer__c result = [SELECT Status__c FROM ContractorWorkOffer__c WHERE Id = :offer.Id];
        System.assertEquals('Offered', result.Status__c);
    }

    @IsTest
    static void testCreateOfferException() {
        ContractorWorkOffer__c offer = getTestOffer();

        Test.startTest();
        ContractorException__c exc = ContractorOfferController.createOfferException(
            offer.Id, 'Parts', 'High', '4h delay'
        );
        Test.stopTest();

        System.assertNotEquals(null, exc.Id);
    }

    @IsTest
    static void testGetContractorPerformance() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;

        Test.startTest();
        ContractorPerformanceSnapshot__c result = ContractorOfferController.getContractorPerformance(accId);
        Test.stopTest();

        System.assertEquals(null, result, 'No snapshot should exist yet');
    }

    @IsTest
    static void testRerouteOffer() {
        ContractorWorkOffer__c offer = getTestOffer();
        offer.Status__c = 'Declined';
        update offer;

        ServiceResource sr = [SELECT Id FROM ServiceResource WHERE RelatedRecordId = :UserInfo.getUserId() AND IsActive = true LIMIT 1];

        OperatingHours oh = ContractorDispatchTestDataFactory.createOperatingHours();
        ServiceTerritory st = ContractorDispatchTestDataFactory.createServiceTerritory(oh.Id);
        insert new ServiceTerritoryMember(
            ServiceTerritoryId = st.Id,
            ServiceResourceId = sr.Id,
            EffectiveStartDate = DateTime.now().addDays(-1)
        );

        Test.startTest();
        ContractorWorkOffer__c newOffer = ContractorOfferController.rerouteOffer(offer.Id, sr.Id);
        Test.stopTest();

        System.assertNotEquals(null, newOffer.Id);
    }

    @IsTest
    static void testResolveWorkOrderContextWithAppointment() {
        Id woId = [SELECT Id FROM WorkOrder LIMIT 1].Id;

        Test.startTest();
        Map<String, Object> context = ContractorOfferController.resolveWorkOrderContext(woId);
        Test.stopTest();

        System.assertEquals(true, context.get('hasAppointments'), 'Should find existing SA');
        System.assertNotEquals(null, context.get('primaryServiceAppointmentId'));

        List<Object> offers = (List<Object>) context.get('offers');
        System.assertEquals(1, offers.size(), 'Should find the offer linked to the SA');
    }

    @IsTest
    static void testResolveWorkOrderContextNoAppointment() {
        WorkOrder wo = new WorkOrder(Subject = 'WO Without SA', Description = 'Test');
        insert wo;

        Test.startTest();
        Map<String, Object> context = ContractorOfferController.resolveWorkOrderContext(wo.Id);
        Test.stopTest();

        System.assertEquals(false, context.get('hasAppointments'), 'No SA should exist');
    }

    @IsTest
    static void testCreateServiceAppointmentForWorkOrder() {
        WorkOrder wo = new WorkOrder(
            Subject = 'New WO for SA creation',
            Description = 'Test',
            StartDate = Date.today(),
            EndDate = Date.today().addDays(5)
        );
        insert wo;

        Test.startTest();
        Id saId = ContractorOfferController.createServiceAppointmentForWorkOrder(wo.Id);
        Test.stopTest();

        System.assertNotEquals(null, saId, 'Should return new SA Id');

        ServiceAppointment sa = [
            SELECT ParentRecordId, Duration, Status
            FROM ServiceAppointment
            WHERE Id = :saId
        ];
        System.assertEquals(wo.Id, sa.ParentRecordId);
        System.assertEquals('None', sa.Status);
    }

    @IsTest
    static void testCreateAndSendOffer() {
        Id saId = [SELECT Id FROM ServiceAppointment LIMIT 1].Id;
        ServiceResource sr = [SELECT Id FROM ServiceResource WHERE RelatedRecordId = :UserInfo.getUserId() AND IsActive = true LIMIT 1];

        OperatingHours oh = ContractorDispatchTestDataFactory.createOperatingHours();
        ServiceTerritory st = ContractorDispatchTestDataFactory.createServiceTerritory(oh.Id);
        insert new ServiceTerritoryMember(
            ServiceTerritoryId = st.Id,
            ServiceResourceId = sr.Id,
            EffectiveStartDate = DateTime.now().addDays(-1)
        );

        Test.startTest();
        ContractorWorkOffer__c result = ContractorOfferController.createAndSendOffer(
            saId, sr.Id, DateTime.now().addHours(24)
        );
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Should return created offer');
        System.assertEquals('Offered', result.Status__c, 'Should be in Offered status after send');
    }

    @IsTest
    static void testRefreshContractorPerformance() {
        Id accId = [SELECT Id FROM Account LIMIT 1].Id;

        Test.startTest();
        ContractorPerformanceSnapshot__c snapshot = ContractorOfferController.refreshContractorPerformance(accId);
        Test.stopTest();

        System.assertNotEquals(null, snapshot.Id, 'Should return a snapshot');
        System.assert(snapshot.TotalOffersInPeriod__c >= 0, 'Should have a total offers count');
    }

    @IsTest
    static void testSearchContractorAccounts() {
        Test.startTest();
        List<Account> results = ContractorOfferController.searchContractorAccounts('Test');
        Test.stopTest();

        System.assert(results.size() > 0, 'Should find at least the test contractor account');
    }
}
