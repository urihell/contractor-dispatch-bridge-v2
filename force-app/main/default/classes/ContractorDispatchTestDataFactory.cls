@IsTest
public class ContractorDispatchTestDataFactory {

    public static Account createContractorAccount() {
        Account acc = new Account(Name = 'Test Contractor Co');
        insert acc;
        return acc;
    }

    public static WorkOrder createWorkOrder() {
        WorkOrder wo = new WorkOrder(
            Subject = 'Test Work Order',
            Description = 'Test access instructions included',
            Priority = 'Medium'
        );
        insert wo;
        return wo;
    }

    public static ServiceAppointment createServiceAppointment(Id parentId) {
        ServiceAppointment sa = new ServiceAppointment(
            ParentRecordId = parentId,
            EarliestStartTime = DateTime.now(),
            DueDate = DateTime.now().addDays(7),
            Duration = 90,
            Status = 'None'
        );
        insert sa;
        return sa;
    }

    public static OperatingHours createOperatingHours() {
        OperatingHours oh = new OperatingHours(Name = 'Test Hours');
        insert oh;
        return oh;
    }

    public static ServiceTerritory createServiceTerritory(Id operatingHoursId) {
        ServiceTerritory st = new ServiceTerritory(
            Name = 'Test Territory',
            OperatingHoursId = operatingHoursId,
            IsActive = true
        );
        insert st;
        return st;
    }

    public static ServiceResource createServiceResource(Id userId) {
        ServiceResource sr = new ServiceResource(
            Name = 'Test Technician',
            RelatedRecordId = userId,
            IsActive = true,
            ResourceType = 'T'
        );
        insert sr;
        return sr;
    }

    public static ContractorWorkOffer__c createOffer(
        Id serviceAppointmentId,
        Id contractorAccountId,
        String status
    ) {
        ContractorWorkOffer__c offer = new ContractorWorkOffer__c(
            ServiceAppointment__c = serviceAppointmentId,
            ContractorAccount__c = contractorAccountId,
            Status__c = status,
            OfferVersion__c = 1,
            OfferedAt__c = DateTime.now(),
            RespondBy__c = DateTime.now().addHours(4),
            ProposedStartTime__c = DateTime.now().addDays(1),
            ProposedEndTime__c = DateTime.now().addDays(1).addHours(2)
        );
        insert offer;
        return offer;
    }

    public static ContractorException__c createException(Id offerId, Id saId) {
        ContractorException__c exc = new ContractorException__c(
            ContractorWorkOffer__c = offerId,
            ServiceAppointment__c = saId,
            ExceptionType__c = 'Parts',
            Severity__c = 'High',
            BlockerStatus__c = 'Active',
            SLAImpact__c = '4h delay'
        );
        insert exc;
        return exc;
    }
}
