public with sharing class ContractorPerformanceBatch implements Database.Batchable<SObject>, Schedulable {

    private Date periodStart;
    private Date periodEnd;

    public ContractorPerformanceBatch() {
        this.periodEnd = Date.today();
        this.periodStart = this.periodEnd.addDays(-30);
    }

    public ContractorPerformanceBatch(Date periodStart, Date periodEnd) {
        this.periodStart = periodStart;
        this.periodEnd = periodEnd;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id FROM Account
            WHERE Id IN (
                SELECT ContractorAccount__c FROM ContractorWorkOffer__c
            )
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        for (Account acc : scope) {
            try {
                ContractorPerformanceService.generateSnapshot(acc.Id, periodStart, periodEnd);
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'Failed to generate snapshot for ' + acc.Id + ': ' + e.getMessage());
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
    }

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ContractorPerformanceBatch(), 10);
    }
}
