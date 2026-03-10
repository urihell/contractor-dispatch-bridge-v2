trigger ContractorWorkOfferTrigger on ContractorWorkOffer__c (after insert, after update) {
    List<ContractorOfferUpdate__e> events = new List<ContractorOfferUpdate__e>();

    for (ContractorWorkOffer__c offer : Trigger.new) {
        // On insert always publish; on update only if status changed
        if (Trigger.isInsert ||
            offer.Status__c != Trigger.oldMap.get(offer.Id).Status__c) {
            events.add(new ContractorOfferUpdate__e(
                OfferId__c = offer.Id,
                ServiceAppointmentId__c = offer.ServiceAppointment__c,
                Status__c = offer.Status__c
            ));
        }
    }

    if (!events.isEmpty()) {
        EventBus.publish(events);
    }
}
