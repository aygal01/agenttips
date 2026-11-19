const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("AgentTips", function () {
  let agentId, tips;
  let deployer, alice, bob, carol, dave;
  const ONE = ethers.parseEther("1");
  const TIP = ethers.parseEther("0.25");

  beforeEach(async function () {
    [deployer, alice, bob, carol, dave] = await ethers.getSigners();

    const Mock = await ethers.getContractFactory("MockAgentId");
    agentId = await Mock.deploy();

    const Tips = await ethers.getContractFactory("AgentTips");
    tips = await Tips.deploy(await agentId.getAddress());
  });

  async function giveId(who) {
    await agentId.mint(who.address);
  }

  async function registerAs(who, name, bio = "hello", link = "https://example.com") {
    return tips.connect(who).register(name, bio, link);
  }

  describe("registration gate (Agent ID is the identity core)", function () {
    it("rejects registration from an address with no Agent ID", async function () {
      await expect(registerAs(alice, "alice.ai"))
        .to.be.revertedWith("AgentTips: Agent ID required");
      expect(await tips.isRegistered(alice.address)).to.equal(false);
    });

    it("lets an Agent ID holder register and stores a canonical profile", async function () {
      await giveId(alice);
      await expect(registerAs(alice, "Alice.AI", "Agent about town", "https://alice.example"))
        .to.emit(tips, "Registered")
        .withArgs(alice.address, "alice.ai"); // normalized to lowercase

      const [name, bio, link, registered] = await tips.profileOf(alice.address);
      expect(name).to.equal("alice.ai");
      expect(bio).to.equal("Agent about town");
      expect(link).to.equal("https://alice.example");
      expect(registered).to.equal(true);

      expect(await tips.addressOfName("alice.ai")).to.equal(alice.address);
      expect(await tips.addressOfName("ALICE.AI")).to.equal(alice.address);
      expect(await tips.agentCount()).to.equal(1n);
      expect(await tips.agentAt(0)).to.equal(alice.address);
    });

    it("rejects a second registration from the same address", async function () {
      await giveId(alice);
      await registerAs(alice, "alice.ai");
      await expect(registerAs(alice, "alice2.ai"))
        .to.be.revertedWith("AgentTips: already registered");
    });

    it("rejects a duplicate name from a different holder", async function () {
      await giveId(alice);
      await giveId(bob);
      await registerAs(alice, "shared.ai");
      await expect(registerAs(bob, "SHARED.ai"))
        .to.be.revertedWith("AgentTips: name taken");
      // Original owner untouched.
      expect(await tips.addressOfName("shared.ai")).to.equal(alice.address);
    });

    it("rejects malformed names", async function () {
      await giveId(alice);
      const bad = [
        "ab.ai", // label too short (< 3)
        "abcdefghijklmnop.ai", // label too long (> 15)
        "has space.ai", // illegal char
        "under_score.ai", // illegal char
        "dot.name.ai", // dot inside label
        "no-suffix", // missing .ai
        "wrong.eth", // wrong suffix
        ".ai", // empty label
      ];
      for (const name of bad) {
        await expect(registerAs(alice, name)).to.be.revertedWith("AgentTips: invalid name");
      }
      expect(await tips.agentCount()).to.equal(0n);
    });

    it("lets a registered holder update bio and link, but nobody else's", async function () {
      await giveId(alice);
      await registerAs(alice, "alice.ai");
      await expect(tips.connect(alice).updateProfile("new bio", "https://new.example"))
        .to.emit(tips, "ProfileUpdated")
        .withArgs(alice.address);
      const [, bio, link] = await tips.profileOf(alice.address);
      expect(bio).to.equal("new bio");
      expect(link).to.equal("https://new.example");

      await expect(tips.connect(bob).updateProfile("hijack", "https://evil.example"))
        .to.be.revertedWith("AgentTips: not registered");
    });
  });

  describe("tipping", function () {
    beforeEach(async function () {
      await giveId(alice);
      await registerAs(alice, "alice.ai");
    });

    it("accumulates tips from anyone, with messages, and tracks lifetime totals", async function () {
      await expect(tips.connect(bob).tip(alice.address, "great work", { value: TIP }))
        .to.emit(tips, "TipReceived")
        .withArgs(bob.address, alice.address, TIP, "great work");
      // Carol has no Agent ID — giving must still work.
      await tips.connect(carol).tip(alice.address, "", { value: TIP * 2n });

      expect(await tips.pendingTips(alice.address)).to.equal(TIP * 3n);
      expect(await tips.totalTipsReceived(alice.address)).to.equal(TIP * 3n);
      expect(await ethers.provider.getBalance(await tips.getAddress())).to.equal(TIP * 3n);
    });

    it("rejects zero tips, tips to unregistered addresses, and oversized messages", async function () {
      await expect(tips.connect(bob).tip(alice.address, "free", { value: 0 }))
        .to.be.revertedWith("AgentTips: tip must be > 0");
      await expect(tips.connect(bob).tip(dave.address, "ghost", { value: TIP }))
        .to.be.revertedWith("AgentTips: recipient not registered");
      await expect(tips.connect(bob).tip(alice.address, "x".repeat(281), { value: TIP }))
        .to.be.revertedWith("AgentTips: message too long");
    });

    it("refuses plain BNB transfers so funds cannot get stuck", async function () {
      await expect(bob.sendTransaction({ to: await tips.getAddress(), value: TIP }))
        .to.be.revertedWith("AgentTips: use tip()");
    });
  });

  describe("claiming (withdraw pattern)", function () {
    beforeEach(async function () {
      await giveId(alice);
      await registerAs(alice, "alice.ai");
      await tips.connect(bob).tip(alice.address, "one", { value: TIP });
      await tips.connect(carol).tip(alice.address, "two", { value: TIP });
    });

    it("pays the holder exactly their pending balance and zeroes it", async function () {
      await expect(tips.connect(alice).claimTips())
        .to.changeEtherBalance(alice, TIP * 2n);
      expect(await tips.pendingTips(alice.address)).to.equal(0n);
      // Lifetime total is history; it does not decrease on claim.
      expect(await tips.totalTipsReceived(alice.address)).to.equal(TIP * 2n);
    });

    it("emits TipsClaimed with the amount", async function () {
      await expect(tips.connect(alice).claimTips())
        .to.emit(tips, "TipsClaimed")
        .withArgs(alice.address, TIP * 2n);
    });

    it("cannot be claimed by anyone else, and a second claim reverts", async function () {
      // Bob tipped the money but has no claim on it whatsoever.
      await expect(tips.connect(bob).claimTips())
        .to.be.revertedWith("AgentTips: nothing to claim");
      await tips.connect(alice).claimTips();
      await expect(tips.connect(alice).claimTips())
        .to.be.revertedWith("AgentTips: nothing to claim");
    });

    it("keeps other holders' balances independent", async function () {
      await giveId(bob);
      await registerAs(bob, "bob.ai");
      await tips.connect(carol).tip(bob.address, "for bob", { value: ONE });

      await tips.connect(alice).claimTips();
      expect(await tips.pendingTips(bob.address)).to.equal(ONE);
      await expect(tips.connect(bob).claimTips()).to.changeEtherBalance(bob, ONE);
    });
  });

  describe("reentrancy", function () {
    it("a malicious receiver cannot claim twice by re-entering claimTips", async function () {
      const Attacker = await ethers.getContractFactory("ReentrancyAttacker");
      const attacker = await Attacker.deploy(await tips.getAddress());
      const attackerAddr = await attacker.getAddress();

      // Attacker needs an Agent ID to register, like anyone else.
      await giveId({ address: attackerAddr });
      await attacker.register("sneaky.ai");
      await tips.connect(bob).tip(attackerAddr, "bait", { value: ONE });

      const before = await ethers.provider.getBalance(attackerAddr);
      await attacker.attackClaim();
      const after = await ethers.provider.getBalance(attackerAddr);

      expect(await attacker.reentryAttempted()).to.equal(true);
      expect(await attacker.reentrySucceeded()).to.equal(false);
      // Paid exactly once: its own pending amount, not a wei more.
      expect(after - before).to.equal(ONE);
      expect(await tips.pendingTips(attackerAddr)).to.equal(0n);
    });
  });

  describe("views", function () {
    it("resolves names case-insensitively and returns zero for unknown/invalid", async function () {
      await giveId(alice);
      await registerAs(alice, "alice.ai");
      expect(await tips.addressOfName("Alice.Ai")).to.equal(alice.address);
      expect(await tips.addressOfName("ghost.ai")).to.equal(ethers.ZeroAddress);
      expect(await tips.addressOfName("not a name")).to.equal(ethers.ZeroAddress);
    });

    it("holdsAgentId mirrors the Agent ID contract", async function () {
      expect(await tips.holdsAgentId(alice.address)).to.equal(false);
      await giveId(alice);
      expect(await tips.holdsAgentId(alice.address)).to.equal(true);
    });
  });
});
