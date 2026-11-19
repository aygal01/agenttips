const { ethers } = require("hardhat");

/**
 * Deploy AgentTips to BNB Smart Chain mainnet.
 *
 * Usage:
 *   PRIVATE_KEY=<deployer key> npx hardhat run scripts/deploy.js --network bsc
 *
 * The key is read from the environment only — never hard-code it, never
 * commit it (.env is gitignored). The deployer gains NO privileges over
 * the contract: AgentTips has no owner and no admin functions. Deployment
 * is the only thing this key is ever needed for.
 *
 * The single constructor argument is the Agent ID contract address
 * (SPACE ID Agent ID, ERC-721, BSC mainnet).
 */
const AGENT_ID_ADDRESS = "0x60b9262456de011f7d15a54cdd8c48baaa8b022f";

async function main() {
  const [deployer] = await ethers.getSigners();
  if (!deployer) {
    throw new Error("No deployer account. Set PRIVATE_KEY in your environment.");
  }
  const network = await ethers.provider.getNetwork();
  if (network.chainId !== 56n) {
    throw new Error(`Expected BNB Smart Chain mainnet (chainId 56), got ${network.chainId}. Use --network bsc.`);
  }

  console.log("Deploying AgentTips…");
  console.log("  deployer:      ", deployer.address);
  console.log("  Agent ID (arg):", AGENT_ID_ADDRESS);

  const Tips = await ethers.getContractFactory("AgentTips");
  const tips = await Tips.deploy(AGENT_ID_ADDRESS);
  await tips.waitForDeployment();

  const address = await tips.getAddress();
  console.log("  AgentTips:     ", address);
  console.log("");
  console.log("Next steps:");
  console.log("  1. Verify on BscScan (see README → Deployment checklist).");
  console.log("  2. Put this address in frontend/index.html → AGENT_TIPS_ADDRESS.");
  console.log("  3. Submit the project to the hackathon with this address.");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
