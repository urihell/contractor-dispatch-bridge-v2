public with sharing class ContractorExceptionService {

    public static ContractorException__c createException(
        Id offerId,
        Id serviceAppointmentId,
        String exceptionType,
        String severity,
        String slaImpact
    ) {
        ContractorException__c exc = new ContractorException__c(
            ContractorWorkOffer__c = offerId,
            ServiceAppointment__c = serviceAppointmentId,
            ExceptionType__c = exceptionType,
            Severity__c = severity,
            SLAImpact__c = slaImpact,
            BlockerStatus__c = 'Active'
        );
        insert exc;

        if (offerId != null) {
            ContractorWorkOffer__c offer = [
                SELECT Id, Status__c FROM ContractorWorkOffer__c
                WHERE Id = :offerId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
            if (offer.Status__c == 'Offered' || offer.Status__c == 'Viewed' || offer.Status__c == 'CounterProposed') {
                offer.Status__c = 'ExceptionRaised';
                offer.LastContractorAction__c = 'Exception: ' + exceptionType;
                offer.LastContractorActionTime__c = DateTime.now();
                update offer;
            }
        }

        return exc;
    }

    public static void resolveException(Id exceptionId, String resolutionNotes) {
        ContractorException__c exc = [
            SELECT Id, BlockerStatus__c, ContractorWorkOffer__c
            FROM ContractorException__c
            WHERE Id = :exceptionId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        exc.BlockerStatus__c = 'Resolved';
        exc.ResolutionNotes__c = resolutionNotes;
        exc.ResolvedAt__c = DateTime.now();
        update exc;
    }

    public static void escalateException(Id exceptionId) {
        ContractorException__c exc = [
            SELECT Id, BlockerStatus__c
            FROM ContractorException__c
            WHERE Id = :exceptionId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        exc.BlockerStatus__c = 'Escalated';
        update exc;
    }

    public static List<ContractorException__c> getActiveExceptions(Id offerId) {
        return [
            SELECT Id, Name, ExceptionType__c, Severity__c, BlockerStatus__c,
                   ExceptionOwner__c, ExceptionOwner__r.Name, SLAImpact__c,
                   ServiceAppointment__c, CreatedDate
            FROM ContractorException__c
            WHERE ContractorWorkOffer__c = :offerId
            AND BlockerStatus__c IN ('Active', 'Escalated')
            WITH SECURITY_ENFORCED
            ORDER BY CreatedDate DESC
        ];
    }
}
