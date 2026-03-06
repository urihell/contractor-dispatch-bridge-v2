public with sharing class ContractorPerformanceService {

    public static ContractorPerformanceSnapshot__c generateSnapshot(
        Id contractorAccountId,
        Date periodStart,
        Date periodEnd
    ) {
        DateTime periodStartDT = DateTime.newInstance(periodStart.year(), periodStart.month(), periodStart.day(), 0, 0, 0);
        DateTime periodEndDT = DateTime.newInstance(periodEnd.year(), periodEnd.month(), periodEnd.day(), 23, 59, 59);

        List<ContractorWorkOffer__c> offers = [
            SELECT Id, Status__c, OfferedAt__c,
                (SELECT RespondedAt__c FROM OfferResponses__r
                 WHERE RespondedAt__c != NULL
                 ORDER BY RespondedAt__c ASC LIMIT 1)
            FROM ContractorWorkOffer__c
            WHERE ContractorAccount__c = :contractorAccountId
            AND OfferedAt__c >= :periodStartDT
            AND OfferedAt__c <= :periodEndDT
            WITH SECURITY_ENFORCED
        ];

        Integer totalOffers = offers.size();
        Integer acceptedCount = 0;
        List<Decimal> responseTimes = new List<Decimal>();

        for (ContractorWorkOffer__c offer : offers) {
            if (offer.Status__c == 'Accepted' || offer.Status__c == 'ScheduledInFSL'
                || offer.Status__c == 'InExecution' || offer.Status__c == 'Completed') {
                acceptedCount++;
            }

            if (!offer.OfferResponses__r.isEmpty() && offer.OfferedAt__c != null) {
                DateTime respondedAt = offer.OfferResponses__r[0].RespondedAt__c;
                Decimal minutes = (respondedAt.getTime() - offer.OfferedAt__c.getTime()) / 60000.0;
                responseTimes.add(minutes);
            }
        }

        Decimal acceptanceRate = totalOffers > 0 ? (Decimal) acceptedCount / totalOffers * 100 : 0;
        Decimal medianResponseTime = calculateMedian(responseTimes);

        Set<Id> offerSAIds = new Set<Id>();
        for (ContractorWorkOffer__c o : offers) {
            if (o.Id != null) {
                offerSAIds.add(o.Id);
            }
        }

        List<ServiceAppointment> relatedSAs = [
            SELECT Id, Status FROM ServiceAppointment
            WHERE Id IN (
                SELECT ServiceAppointment__c FROM ContractorWorkOffer__c
                WHERE ContractorAccount__c = :contractorAccountId
                AND OfferedAt__c >= :periodStartDT
                AND OfferedAt__c <= :periodEndDT
            )
            WITH SECURITY_ENFORCED
        ];

        Decimal completedCount = 0;
        Decimal cannotCompleteCount = 0;
        for (ServiceAppointment sa : relatedSAs) {
            if (sa.Status == 'Completed') {
                completedCount++;
            } else if (sa.Status == 'Cannot Complete') {
                cannotCompleteCount++;
            }
        }

        Decimal scheduleAdherence = (completedCount + cannotCompleteCount) > 0
            ? completedCount / (completedCount + cannotCompleteCount) * 100
            : 0;

        Decimal cannotCompleteRate = (completedCount + cannotCompleteCount) > 0
            ? cannotCompleteCount / (completedCount + cannotCompleteCount) * 100
            : 0;

        Integer totalExceptions = [
            SELECT COUNT()
            FROM ContractorException__c
            WHERE ContractorWorkOffer__c IN (
                SELECT Id FROM ContractorWorkOffer__c
                WHERE ContractorAccount__c = :contractorAccountId
                AND OfferedAt__c >= :periodStartDT
                AND OfferedAt__c <= :periodEndDT
            )
            WITH SECURITY_ENFORCED
        ];

        Decimal csatProxy = calculateCSATProxy(acceptanceRate, scheduleAdherence, cannotCompleteRate);

        ContractorPerformanceSnapshot__c snapshot = new ContractorPerformanceSnapshot__c(
            ContractorAccount__c = contractorAccountId,
            SnapshotDate__c = Date.today(),
            AcceptanceRate__c = acceptanceRate,
            MedianResponseTimeMinutes__c = medianResponseTime,
            ScheduleAdherence__c = scheduleAdherence,
            CannotCompleteRate__c = cannotCompleteRate,
            TotalOffersInPeriod__c = totalOffers,
            TotalExceptionsInPeriod__c = totalExceptions,
            CSATProxy__c = csatProxy
        );
        insert snapshot;

        return snapshot;
    }

    private static Decimal calculateMedian(List<Decimal> values) {
        if (values.isEmpty()) {
            return 0;
        }
        values.sort();
        Integer size = values.size();
        if (Math.mod(size, 2) == 0) {
            return (values[size / 2 - 1] + values[size / 2]) / 2;
        }
        return values[size / 2];
    }

    private static Decimal calculateCSATProxy(
        Decimal acceptanceRate,
        Decimal scheduleAdherence,
        Decimal cannotCompleteRate
    ) {
        Decimal score = 0;
        score += (acceptanceRate / 100) * 1.5;
        score += (scheduleAdherence / 100) * 2.5;
        score -= (cannotCompleteRate / 100) * 1.0;
        return Math.max(0, Math.min(5, score.setScale(2)));
    }
}
