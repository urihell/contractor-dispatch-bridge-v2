@IsTest
private class ContractorDispatchSetupServiceTest {
    @IsTest
    static void testGetSetupHealthStatus() {
        Test.startTest();
        Map<String, Object> status = ContractorDispatchSetupService.getSetupHealthStatus();
        Test.stopTest();

        System.assert(status.containsKey('hasOfferExpirationSchedule'));
        System.assert(status.containsKey('hasPerformanceSnapshotSchedule'));
        System.assert(status.containsKey('cdcReminder'));
        System.assert(status.containsKey('isHealthy'));
    }
}
