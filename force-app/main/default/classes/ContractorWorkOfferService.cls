public without sharing class ContractorWorkOfferService {

    private static final Map<String, Set<String>> VALID_TRANSITIONS = new Map<String, Set<String>>{
        'Draft' => new Set<String>{ 'Offered', 'Cancelled' },
        'Offered' => new Set<String>{ 'Viewed', 'Expired', 'ExceptionRaised', 'Cancelled' },
        'Viewed' => new Set<String>{ 'Accepted', 'Declined', 'CounterProposed', 'ExceptionRaised', 'Cancelled' },
        'CounterProposed' => new Set<String>{ 'Accepted', 'Declined', 'ExceptionRaised', 'Cancelled' },
        'Accepted' => new Set<String>{ 'ScheduledInFSL', 'Cancelled' },
        'ScheduledInFSL' => new Set<String>{ 'InExecution', 'Cancelled' },
        'InExecution' => new Set<String>{ 'Completed', 'CannotComplete' },
        'ExceptionRaised' => new Set<String>{ 'Offered', 'Expired', 'Cancelled' }
    };

    public static ContractorWorkOffer__c createOffer(
        Id serviceAppointmentId,
        Id contractorAccountId,
        Id serviceResourceId,
        DateTime respondBy
    ) {
        ContractorWorkOffer__c offer = new ContractorWorkOffer__c(
            ServiceAppointment__c = serviceAppointmentId,
            ContractorAccount__c = contractorAccountId,
            ProposedServiceResource__c = serviceResourceId,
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

        if (offer.ProposedServiceResource__c != null) {
            assignAndScheduleSA(offer.ServiceAppointment__c, offer.ProposedServiceResource__c, offer.ProposedStartTime__c, offer.ProposedEndTime__c);
        }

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

        // Update SA status to Dispatched
        if (offer.ServiceAppointment__c != null) {
            ServiceAppointment sa = [
                SELECT Id, Status FROM ServiceAppointment
                WHERE Id = :offer.ServiceAppointment__c LIMIT 1
            ];
            sa.Status = 'Dispatched';
            update sa;
        }

        offer.Status__c = 'Accepted';
        if (proposedResourceId != null) {
            offer.ProposedServiceResource__c = proposedResourceId;
        }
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

        if (offer.ServiceAppointment__c != null) {
            handleDeclinedSA(offer.ServiceAppointment__c, offer.ProposedServiceResource__c);
        }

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
            ORDER BY RespondedAt__c DESC
            LIMIT 1
        ];

        offer.Status__c = 'Accepted';
        if (!responses.isEmpty()) {
            offer.ProposedStartTime__c = responses[0].CounterProposedStart__c;
            offer.ProposedEndTime__c = responses[0].CounterProposedEnd__c;
        }

        // Update SA status to Dispatched
        if (offer.ServiceAppointment__c != null) {
            ServiceAppointment sa = [
                SELECT Id, Status FROM ServiceAppointment
                WHERE Id = :offer.ServiceAppointment__c LIMIT 1
            ];
            sa.Status = 'Dispatched';
            // Update schedule times if counter-proposed
            if (!responses.isEmpty()) {
                sa.SchedStartTime = responses[0].CounterProposedStart__c;
                sa.SchedEndTime = responses[0].CounterProposedEnd__c;
            }
            update sa;
        }

        update offer;
    }

    public static void rejectCounter(Id offerId, String reason) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Declined');

        ContractorOfferResponse__c response = new ContractorOfferResponse__c(
            ContractorWorkOffer__c = offerId,
            ResponseType__c = 'CounterRejected',
            RespondedAt__c = DateTime.now(),
            DeclineReason__c = 'CounterRejected',
            DeclineReasonDetail__c = reason
        );
        insert response;

        offer.Status__c = 'Offered';
        offer.OfferVersion__c = offer.OfferVersion__c + 1;
        offer.OfferedAt__c = DateTime.now();
        offer.LastContractorAction__c = 'Counter Rejected';
        offer.LastContractorActionTime__c = DateTime.now();
        update offer;
    }

    public static void cancelOffer(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Cancelled');

        offer.Status__c = 'Cancelled';
        update offer;

        if (offer.ServiceAppointment__c != null) {
            ServiceAppointment sa = [
                SELECT Id, Status FROM ServiceAppointment
                WHERE Id = :offer.ServiceAppointment__c LIMIT 1
            ];
            sa.Status = 'Canceled';
            update sa;
        }
    }

    public static void expireOffer(Id offerId) {
        ContractorWorkOffer__c offer = getOffer(offerId);
        validateTransition(offer.Status__c, 'Expired');

        offer.Status__c = 'Expired';
        update offer;
    }

    public static ContractorWorkOffer__c rerouteOffer(Id offerId, Id newServiceResourceId) {
        ContractorWorkOffer__c oldOffer = getOffer(offerId);

        if (oldOffer.Status__c != 'Declined' && oldOffer.Status__c != 'Expired') {
            oldOffer.Status__c = 'Expired';
            update oldOffer;
        }

        ServiceResource sr = [
            SELECT Id, AccountId FROM ServiceResource
            WHERE Id = :newServiceResourceId LIMIT 1
        ];

        ContractorWorkOffer__c newOffer = new ContractorWorkOffer__c(
            ServiceAppointment__c = oldOffer.ServiceAppointment__c,
            ContractorAccount__c = sr.AccountId,
            ProposedServiceResource__c = newServiceResourceId,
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

    // --- Private helpers ---

    private static void assignAndScheduleSA(Id saId, Id serviceResourceId, DateTime proposedStart, DateTime proposedEnd) {
        ServiceAppointment sa = [
            SELECT Id, Status, SchedStartTime, SchedEndTime, EarliestStartTime, DueDate
            FROM ServiceAppointment
            WHERE Id = :saId LIMIT 1
        ];

        // Set schedule times — use proposed times if available, otherwise use earliest/due
        sa.SchedStartTime = proposedStart != null ? proposedStart : sa.EarliestStartTime;
        sa.SchedEndTime = proposedEnd != null ? proposedEnd : sa.DueDate;
        sa.Status = 'Scheduled';
        update sa;

        // Create AssignedResource if not already assigned
        List<AssignedResource> existing = [
            SELECT Id FROM AssignedResource
            WHERE ServiceAppointmentId = :saId
            AND ServiceResourceId = :serviceResourceId
            LIMIT 1
        ];
        if (existing.isEmpty()) {
            insert new AssignedResource(
                ServiceAppointmentId = saId,
                ServiceResourceId = serviceResourceId
            );
        }
    }

    private static void handleDeclinedSA(Id originalSaId, Id declinedResourceId) {
        ServiceAppointment originalSa = [
            SELECT Id, ParentRecordId, EarliestStartTime, DueDate, Duration,
                   Street, City, State, PostalCode, Country, Description, Status
            FROM ServiceAppointment
            WHERE Id = :originalSaId LIMIT 1
        ];

        // Clone the SA for re-dispatch
        ServiceAppointment clonedSa = new ServiceAppointment(
            ParentRecordId = originalSa.ParentRecordId,
            EarliestStartTime = originalSa.EarliestStartTime,
            DueDate = originalSa.DueDate,
            Duration = originalSa.Duration,
            Street = originalSa.Street,
            City = originalSa.City,
            State = originalSa.State,
            PostalCode = originalSa.PostalCode,
            Country = originalSa.Country,
            Description = originalSa.Description,
            Status = 'None'
        );
        insert clonedSa;

        // Cancel the original SA
        originalSa.Status = 'Canceled';
        update originalSa;

        // Add ResourcePreference exclusion on the parent Work Order
        if (originalSa.ParentRecordId != null && declinedResourceId != null) {
            List<ResourcePreference> existingPrefs = [
                SELECT Id FROM ResourcePreference
                WHERE RelatedRecordId = :originalSa.ParentRecordId
                AND ServiceResourceId = :declinedResourceId
                LIMIT 1
            ];
            if (existingPrefs.isEmpty()) {
                insert new ResourcePreference(
                    RelatedRecordId = originalSa.ParentRecordId,
                    ServiceResourceId = declinedResourceId,
                    PreferenceType = 'Excluded'
                );
            }
        }
    }

    private static ContractorWorkOffer__c getOffer(Id offerId) {
        List<ContractorWorkOffer__c> offers = [
            SELECT Id, Status__c, ServiceAppointment__c, ContractorAccount__c,
                   OfferedAt__c, RespondBy__c, OfferVersion__c, ProposedStartTime__c,
                   ProposedEndTime__c, ProposedServiceResource__c, ReadinessScore__c,
                   RiskLevel__c, LastContractorAction__c, LastContractorActionTime__c
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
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