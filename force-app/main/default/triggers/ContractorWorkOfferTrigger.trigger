trigger ContractorWorkOfferTrigger on ContractorWorkOffer__c (after insert, after update) {
    // Platform Event publishing removed — real-time notifications now handled
    // by Change Data Capture (CDC) on ContractorWorkOffer__c.
    // Enable CDC in Setup > Change Data Capture > ContractorWorkOffer__c.
}
