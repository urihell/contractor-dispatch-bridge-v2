public with sharing class ContractorWorkOfferService {

    private static final Map<String, Set<String>> VALID_TRANSITIONS = new Map<String, Set<String>>{
        'Draft' => new Set<String>{ 'Offered' },
        'Offered' => new Set<String>{ 'Viewed', 'Expired', 'ExceptionRaised' },
        'Viewed' => new Set<String>{ 'Accepted', 'Declined', 'CounterProposed', 'ExceptionRaised' },
        'CounterProposed' => new Set<String>{ 'Accepted', 'Declined', 'ExceptionRaised' },
        'Accepted' => new Set<String>{ 'ScheduledInFSL' },
        'ScheduledInFSL' => new Set<String>{ 'InExecution' },
        'InExecution' => new Set<String>{ 'Completed', 'CannotComplete' },
        'ExceptionRaised' => new Set<String>{ 'Offered', 'Expired' }
    };

    public static ContractorWorkOffer__c createOffer(
        Id serviceAppointmentId,
        Id contractorAccountId,
        DateTime respondBy
    ) {
        ContractorWorkOffer__c offer = new ContractorWorkOffer__c(
            ServiceAppointment__c = serviceAppointmentId,
            ContractorAccount__c = contractorAccountId,
            RespondBy__c = respondBy,
            Status__c = 'Draft',
            OfferVersion__c = 1
        );
        insert offer;

        ContractorReadinessService.performReadinessCheck(offer.Id);

        return offer;
    }

    public static void sendOffer(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Offered');

        offer.Status__c = 'Offered';
        offer.OfferedAt__c = DateTime.now();
        update offer;
    }

    public static void markViewed(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Viewed');

        offer.Status__c = 'Viewed';
        offer.LastContractorAction__c = 'Viewed';
        offer.LastContractorActionTime__c = DateTime.now();
        update offer;
    }

    public static void acceptOffer(Id offerId, Id proposedResourceId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Accepted');

        ContractorOfferResponse__c response = new ContractorOfferResponse__c(
            ContractorWorkOffer__c = offerId,
            ResponseType__c = 'Accept',
            RespondedAt__c = DateTime.now()
        );
        insert response;

        offer.Status__c = 'Accepted';
        offer.ProposedServiceResource__c = proposedResourceId;
        offer.LastContractorAction__c = 'Accepted';
        offer.LastContractorActionTime__c = DateTime.now();
        update offer;
    }

    public static void declineOffer(Id offerId, String reason, String detail) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Declined');

        ContractorOfferResponse__c response = new ContractorOfferResponse__c(
            ContractorWorkOffer__c = offerId,
            ResponseType__c = 'Decline',
            RespondedAt__c = DateTime.now(),
            DeclineReason__c = reason,
            DeclineReasonDetail__c = detail
        );
        insert response;

        offer.Status__c = 'Declined';
        offer.LastContractorAction__c = 'Declined - ' + reason;
        offer.LastContractorActionTime__c = DateTime.now();
        update offer;
    }

    public static void counterPropose(
        Id offerId,
        DateTime proposedStart,
        DateTime proposedEnd,
        String crewInfo
    ) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'CounterProposed');

        ContractorOfferResponse__c response = new ContractorOfferResponse__c(
            ContractorWorkOffer__c = offerId,
            ResponseType__c = 'Counter',
            RespondedAt__c = DateTime.now(),
            CounterProposedStart__c = proposedStart,
            CounterProposedEnd__c = proposedEnd,
            CounterProposedCrew__c = crewInfo
        );
        insert response;

        offer.Status__c = 'CounterProposed';
        offer.LastContractorAction__c = 'Counter Proposed';
        offer.LastContractorActionTime__c = DateTime.now();
        update offer;
    }

    public static void approveCounter(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Accepted');

        List<ContractorOfferResponse__c> responses = [
            SELECT CounterProposedStart__c, CounterProposedEnd__c, CounterProposedCrew__c
            FROM ContractorOfferResponse__c
            WHERE ContractorWorkOffer__c = :offerId
            AND ResponseType__c = 'Counter'
            WITH SECURITY_ENFORCED
            ORDER BY RespondedAt__c DESC
            LIMIT 1
        ];

        offer.Status__c = 'Accepted';
        if (!responses.isEmpty()) {
            offer.ProposedStartTime__c = responses[0].CounterProposedStart__c;
            offer.ProposedEndTime__c = responses[0].CounterProposedEnd__c;
        }
        update offer;
    }

    public static void rejectCounter(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Declined');

        offer.Status__c = 'Offered';
        offer.OfferVersion__c = offer.OfferVersion__c + 1;
        offer.OfferedAt__c = DateTime.now();
        update offer;
    }

    public static void expireOffer(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Expired');

        offer.Status__c = 'Expired';
        update offer;
    }

    public static ContractorWorkOffer__c rerouteOffer(Id offerId, Id newContractorAccountId) {
        ContractorWorkOffer__c oldOffer = getOffer(offerId);

        if (oldOffer.Status__c != 'Declined' && oldOffer.Status__c != 'Expired') {
            oldOffer.Status__c = 'Expired';
            update oldOffer;
        }

        ContractorWorkOffer__c newOffer = new ContractorWorkOffer__c(
            ServiceAppointment__c = oldOffer.ServiceAppointment__c,
            ContractorAccount__c = newContractorAccountId,
            RespondBy__c = oldOffer.RespondBy__c,
            Status__c = 'Draft',
            OfferVersion__c = 1,
            ProposedStartTime__c = oldOffer.ProposedStartTime__c,
            ProposedEndTime__c = oldOffer.ProposedEndTime__c
        );
        insert newOffer;

        ContractorReadinessService.performReadinessCheck(newOffer.Id);

        return newOffer;
    }

    private static ContractorWorkOffer__c getOffer(Id offerId) {
        List<ContractorWorkOffer__c> offers = [
            SELECT Id, Status__c, ServiceAppointment__c, ContractorAccount__c,
                   OfferedAt__c, RespondBy__c, OfferVersion__c, ProposedStartTime__c,
                   ProposedEndTime__c, ProposedServiceResource__c, ReadinessScore__c,
                   RiskLevel__c, LastContractorAction__c, LastContractorActionTime__c
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        if (offers.isEmpty()) {
            throw new ContractorDispatchException('Work offer not found: ' + offerId);
        }
        return offers[0];
    }

    private static void validateTransition(String currentStatus, String newStatus) {
        Set<String> allowed = VALID_TRANSITIONS.get(currentStatus);
        if (allowed == null || !allowed.contains(newStatus)) {
            throw new ContractorDispatchException(
                'Invalid status transition from ' + currentStatus + ' to ' + newStatus
            );
        }
    }
}
