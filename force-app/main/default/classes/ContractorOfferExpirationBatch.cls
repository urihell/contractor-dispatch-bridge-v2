public with sharing class ContractorOfferExpirationBatch implements Database.Batchable<SObject>, Schedulable {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        DateTime now = DateTime.now();
        return Database.getQueryLocator([
            SELECT Id, Status__c
            FROM ContractorWorkOffer__c
            WHERE RespondBy__c < :now
            AND Status__c IN ('Offered', 'Viewed')
        ]);
    }

    public void execute(Database.BatchableContext bc, List<ContractorWorkOffer__c> scope) {
        List<ContractorWorkOffer__c> toExpire = new List<ContractorWorkOffer__c>();
        for (ContractorWorkOffer__c offer : scope) {
            offer.Status__c = 'Expired';
            toExpire.add(offer);
        }
        update toExpire;
    }

    public void finish(Database.BatchableContext bc) {
    }

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ContractorOfferExpirationBatch(), 200);
    }
}
