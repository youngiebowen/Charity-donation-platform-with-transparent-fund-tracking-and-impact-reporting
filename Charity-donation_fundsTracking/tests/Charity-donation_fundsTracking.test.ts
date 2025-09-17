import { describe, it, expect, beforeEach } from 'vitest';
import { Clarinet, Tx, Chain, Account, types } from '@hirosystems/clarinet-js';

const CONTRACT_NAME = 'charity-donation-platform';

describe('Charity Donation Platform Tests', () => {
  let chain;
  let accounts;
  let deployer, wallet1, wallet2, donor1, donor2;

  beforeEach(() => {
    chain = new Chain();
    accounts = chain.getAccounts();
    
    // Setup test accounts
    deployer = accounts.get('deployer');
    wallet1 = accounts.get('wallet_1');
    wallet2 = accounts.get('wallet_2'); 
    donor1 = accounts.get('wallet_3');
    donor2 = accounts.get('wallet_4');
  });

  describe('Charity Registration', () => {
    it('should allow contract owner to register a charity', () => {
      const registerTx = Tx.contractCall(
        CONTRACT_NAME,
        'register-charity',
        [
          types.ascii('Test Charity'),
          types.ascii('A charity for testing purposes'),
          types.principal(wallet1.address),
          types.ascii('Education')
        ],
        deployer.address
      );

      const block = chain.mineBlock([registerTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(ok u1)');
      
      // Verify charity was created
      const getCharityTx = Tx.contractCall(
        CONTRACT_NAME,
        'get-charity',
        [types.uint(1)],
        deployer.address
      );
      
      const getBlock = chain.mineBlock([getCharityTx]);
      const charityData = getBlock.receipts[0].result;
      
      expect(charityData).toContain('Test Charity');
      expect(charityData).toContain('Education');
    });

    it('should not allow non-owner to register charity', () => {
      const registerTx = Tx.contractCall(
        CONTRACT_NAME,
        'register-charity',
        [
          types.ascii('Unauthorized Charity'),
          types.ascii('Should not be created'),
          types.principal(wallet1.address),
          types.ascii('Health')
        ],
        wallet1.address // Non-owner trying to register
      );

      const block = chain.mineBlock([registerTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(err u100)'); // ERR-NOT-AUTHORIZED
    });
  });

  describe('Donations', () => {
    beforeEach(() => {
      // Register a charity first
      const registerTx = Tx.contractCall(
        CONTRACT_NAME,
        'register-charity',
        [
          types.ascii('Test Charity'),
          types.ascii('A charity for testing'),
          types.principal(wallet1.address),
          types.ascii('Education')
        ],
        deployer.address
      );
      chain.mineBlock([registerTx]);
    });

    it('should allow donations to active charity', () => {
      const donationAmount = 1000000; // 1 STX in microSTX
      
      const donateTx = Tx.contractCall(
        CONTRACT_NAME,
        'donate',
        [
          types.uint(1), // charity-id
          types.uint(donationAmount),
          types.ascii('Great cause!')
        ],
        donor1.address
      );

      const block = chain.mineBlock([donateTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(ok u1)'); // donation-id 1
      
      // Check STX transfer occurred
      expect(receipt.events).toHaveLength(1);
      expect(receipt.events[0].type).toBe('stx_transfer_event');
      expect(receipt.events[0].stx_transfer_event.amount).toBe(donationAmount.toString());
    });

    it('should reject donation to non-existent charity', () => {
      const donateTx = Tx.contractCall(
        CONTRACT_NAME,
        'donate',
        [
          types.uint(999), // non-existent charity
          types.uint(1000000),
          types.ascii('Should fail')
        ],
        donor1.address
      );

      const block = chain.mineBlock([donateTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(err u101)'); // ERR-CHARITY-NOT-FOUND
    });

    it('should reject zero amount donations', () => {
      const donateTx = Tx.contractCall(
        CONTRACT_NAME,
        'donate',
        [
          types.uint(1),
          types.uint(0), // zero amount
          types.ascii('Zero donation')
        ],
        donor1.address
      );

      const block = chain.mineBlock([donateTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(err u103)'); // ERR-INVALID-AMOUNT
    });
  });

  describe('Impact Reports', () => {
    beforeEach(() => {
      // Register charity and make donation
      const registerTx = Tx.contractCall(
        CONTRACT_NAME,
        'register-charity',
        [
          types.ascii('Test Charity'),
          types.ascii('A charity for testing'),
          types.principal(wallet1.address),
          types.ascii('Education')
        ],
        deployer.address
      );
      
      const donateTx = Tx.contractCall(
        CONTRACT_NAME,
        'donate',
        [
          types.uint(1),
          types.uint(2000000),
          types.ascii('Initial donation')
        ],
        donor1.address
      );
      
      chain.mineBlock([registerTx, donateTx]);
    });

    it('should allow charity wallet to submit impact report', () => {
      const reportTx = Tx.contractCall(
        CONTRACT_NAME,
        'submit-impact-report',
        [
          types.uint(1), // charity-id
          types.ascii('Education Program Q1'),
          types.ascii('We provided books and supplies to 50 students in rural areas'),
          types.uint(1500000), // funds used
          types.uint(50), // beneficiaries count
          types.ascii('0x123456789abcdef') // evidence hash
        ],
        wallet1.address // charity wallet
      );

      const block = chain.mineBlock([reportTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(ok u1)'); // report-id 1
    });

    it('should not allow non-charity wallet to submit report', () => {
      const reportTx = Tx.contractCall(
        CONTRACT_NAME,
        'submit-impact-report',
        [
          types.uint(1),
          types.ascii('Fake Report'),
          types.ascii('This should not work'),
          types.uint(100000),
          types.uint(10),
          types.ascii('0xfakehash')
        ],
        donor1.address // not the charity wallet
      );

      const block = chain.mineBlock([reportTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(err u100)'); // ERR-NOT-AUTHORIZED
    });
  });

  describe('Fund Allocation', () => {
    beforeEach(() => {
      // Setup charity with donation
      const setupTxs = [
        Tx.contractCall(CONTRACT_NAME, 'register-charity', [
          types.ascii('Test Charity'),
          types.ascii('Testing fund allocation'),
          types.principal(wallet1.address),
          types.ascii('Health')
        ], deployer.address),
        
        Tx.contractCall(CONTRACT_NAME, 'donate', [
          types.uint(1),
          types.uint(5000000),
          types.ascii('Large donation')
        ], donor1.address)
      ];
      
      chain.mineBlock(setupTxs);
    });

    it('should allow charity to allocate funds', () => {
      const allocateTx = Tx.contractCall(
        CONTRACT_NAME,
        'allocate-funds',
        [
          types.uint(1), // charity-id
          types.uint(3000000), // amount to allocate
          types.ascii('Medical supplies purchase')
        ],
        wallet1.address // charity wallet
      );

      const block = chain.mineBlock([allocateTx]);
      const receipt = block.receipts[0];
      
      expect(receipt.result).toEqual('(ok u3)'); // allocation-id
    });
  });

  describe('Platform Statistics', () => {
    it('should return correct platform stats', () => {
      // Register multiple charities and donations
      const setupTxs = [
        Tx.contractCall(CONTRACT_NAME, 'register-charity', [
          types.ascii('Charity 1'), types.ascii('First charity'),
          types.principal(wallet1.address), types.ascii('Education')
        ], deployer.address),
        
        Tx.contractCall(CONTRACT_NAME, 'register-charity', [
          types.ascii('Charity 2'), types.ascii('Second charity'),
          types.principal(wallet2.address), types.ascii('Health')
        ], deployer.address),
        
        Tx.contractCall(CONTRACT_NAME, 'donate', [
          types.uint(1), types.uint(1000000), types.ascii('Donation 1')
        ], donor1.address),
        
        Tx.contractCall(CONTRACT_NAME, 'donate', [
          types.uint(2), types.uint(2000000), types.ascii('Donation 2')
        ], donor2.address)
      ];
      
      chain.mineBlock(setupTxs);
      
      const statsTx = Tx.contractCall(
        CONTRACT_NAME,
        'get-platform-stats',
        [],
        deployer.address
      );
      
      const block = chain.mineBlock([statsTx]);
      const stats = block.receipts[0].result;
      
      expect(stats).toContain('total-charities: u2');
      expect(stats).toContain('total-donations: u2');
    });
  });
});