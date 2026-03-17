@IsTest
private class ContractorFSLSchedulingServiceTest {

    @TestSetup
    static void setupTestData() {
        Account acc = ContractorDispatchTestDataFactory.createContractorAccount();
        WorkOrder wo = ContractorDispatchTestDataFactory.createWorkOrder();
        ServiceAppointment sa = ContractorDispatchTestDataFactory.createServiceAppointment(wo.Id);
    }

    private static ServiceAppointment getTestSA() {
        return [SELECT Id, ServiceTerritoryId FROM ServiceAppointment LIMIT 1];
    }

    @IsTest
    static void testGetCandidatesNoTerritory() {
        ServiceAppointment sa = getTestSA();

        Test.startTest();
        List<Map<String, Object>> candidates = ContractorFSLSchedulingService.getCandidates(sa.Id, null);
        Test.stopTest();

        System.assertEquals(0, candidates.size(), 'No candidates when SA has no territory');
    }

    @IsTest
    static void testGetCandidatesWithTerritoryNoPolicy() {
        ServiceAppointment sa = getTestSA();

        // Set up territory and contractor resource
        OperatingHours oh = ContractorDispatchTestDataFactory.createOperatingHours();
        ServiceTerritory st = ContractorDispatchTestDataFactory.createServiceTerritory(oh.Id);
        ServiceResource sr = ContractorDispatchTestDataFactory.createServiceResource(UserInfo.getUserId());
        sr.Is_Contractor__c = true;
        update sr;

        ServiceTerritoryMember stm = new ServiceTerritoryMember(
            ServiceTerritoryId = st.Id,
            ServiceResourceId = sr.Id,
            EffectiveStartDate = DateTime.now().addDays(-1)
        );
        insert stm;

        sa.ServiceTerritoryId = st.Id;
        update sa;

        Test.startTest();
        List<Map<String, Object>> candidates = ContractorFSLSchedulingService.getCandidates(sa.Id, null);
        Test.stopTest();

        // Contractor should appear as ungraded candidate (no FSL policy available in test context)
        Boolean foundContractor = false;
        for (Map<String, Object> c : candidates) {
            if (c.get('serviceResourceId') == sr.Id) {
                foundContractor = true;
                System.assertEquals(true, c.get('isContractor'));
            }
        }
        System.assert(foundContractor, 'Contractor resource should appear in candidates');
    }
}
