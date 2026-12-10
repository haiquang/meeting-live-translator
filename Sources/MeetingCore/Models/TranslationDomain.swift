import Foundation

public enum DomainCategory: String, CaseIterable, Identifiable, Sendable {
    case general
    case technology
    case business
    case operations
    case specialized

    public var id: String { rawValue }

    public var displayName: String {
        displayName(in: .vietnamese)
    }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .general: return lang.text("Mặc định", "Default")
        case .technology: return lang.text("Công nghệ & Kỹ thuật", "Technology & Engineering")
        case .business: return lang.text("Kinh doanh & Tài chính", "Business & Finance")
        case .operations: return lang.text("Vận hành & Chuỗi cung ứng", "Operations & Supply Chain")
        case .specialized: return lang.text("Chuyên môn & Dịch vụ", "Specialized & Services")
        }
    }
}

public struct TranslationDomain: Identifiable, Hashable, Sendable {
    public static let defaultID = "general"

    public let id: String
    public let category: DomainCategory
    public let displayName: String
    public let shortLabel: String
    public let englishName: String
    public let subtitle: String
    public let promptGuidance: String
    public let searchKeywords: [String]

    public var isDefault: Bool { id == Self.defaultID }

    public func localizedDisplayName(in lang: AppLanguage) -> String {
        if lang.isVietnamese {
            return displayName
        }
        if isDefault {
            return lang.text("Bình thường (Mặc định)", "General (Default)")
        }
        return lang.text(displayName, englishName)
    }

    public func localizedShortLabel(in lang: AppLanguage) -> String {
        if lang.isVietnamese {
            return shortLabel
        }
        let enShort: String
        switch id {
        case "general": enShort = "General"
        case "software_it": enShort = "IT / Dev"
        case "ai_data": enShort = "AI & Data"
        case "cloud_devops": enShort = "Cloud / DevOps"
        case "cybersecurity": enShort = "Security"
        case "erp_sap": enShort = "ERP / SAP"
        case "product_ux": enShort = "Product / UX"
        case "telecom_network": enShort = "Telecom"
        case "finance_banking": enShort = "Finance"
        case "investment_crypto": enShort = "VC / Web3"
        case "insurance": enShort = "Insurance"
        case "marketing_growth": enShort = "Marketing"
        case "sales_b2b": enShort = "B2B Sales"
        case "ecommerce_retail": enShort = "E-commerce"
        case "logistics_supply_chain": enShort = "Logistics"
        case "manufacturing_iot": enShort = "Manufacturing"
        case "automotive_aviation": enShort = "Auto / Aero"
        case "energy_esg": enShort = "Energy / ESG"
        case "legal_compliance": enShort = "Legal"
        case "medical_healthcare": enShort = "Healthcare"
        case "construction_realestate": enShort = "Real Estate"
        case "hr_recruiting": enShort = "HR / Talent"
        case "education_academic": enShort = "Education"
        case "gaming_media": enShort = "Gaming / Media"
        case "hospitality_travel": enShort = "Hospitality"
        case "agriculture_food": enShort = "Agriculture"
        default:
            let head = englishName
                .components(separatedBy: CharacterSet(charactersIn: "&,"))
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? shortLabel
            enShort = head.count <= 16 ? head : String(head.prefix(15)) + "…"
        }
        return lang.text(shortLabel, enShort)
    }

    public init(
        id: String,
        category: DomainCategory,
        displayName: String,
        shortLabel: String,
        englishName: String,
        subtitle: String,
        promptGuidance: String,
        searchKeywords: [String]
    ) {
        self.id = id
        self.category = category
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.englishName = englishName
        self.subtitle = subtitle
        self.promptGuidance = promptGuidance
        self.searchKeywords = searchKeywords
    }

    public static var general: TranslationDomain {
        catalog[0]
    }

    public static func resolve(id: String) -> TranslationDomain {
        let cleaned = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return .general }
        return catalog.first { $0.id.caseInsensitiveCompare(cleaned) == .orderedSame } ?? .general
    }

    public static func search(_ query: String) -> [TranslationDomain] {
        let normalizedQuery = normalizeForSearch(query)
        let tokens = normalizedQuery
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else {
            return catalog
        }

        return catalog.filter { domain in
            let haystack = normalizeForSearch([
                domain.id,
                domain.displayName,
                domain.shortLabel,
                domain.englishName,
                domain.subtitle,
                domain.category.displayName,
                domain.searchKeywords.joined(separator: " ")
            ].joined(separator: " "))

            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private static func normalizeForSearch(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        return folded
    }

    public static let catalog: [TranslationDomain] = [
        // MARK: - Mặc định
        TranslationDomain(
            id: "general",
            category: .general,
            displayName: "Bình thường (Mặc định)",
            shortLabel: "Bình thường",
            englishName: "General Business & Everyday Conversation",
            subtitle: "Dịch tự nhiên theo ngữ cảnh cuộc họp thông thường",
            promptGuidance: "Translate clearly and idiomatically for general meetings and conversations, preserving proper nouns and common acronyms without forcing niche jargon.",
            searchKeywords: ["binh thuong", "mac dinh", "default", "normal", "general", "co ban", "thong thuong"]
        ),

        // MARK: - Công nghệ & Kỹ thuật
        TranslationDomain(
            id: "software_it",
            category: .technology,
            displayName: "CNTT & Phần mềm",
            shortLabel: "CNTT / Dev",
            englishName: "Software Engineering & Information Technology",
            subtitle: "Lập trình, API, architecture, sprint, QA, release",
            promptGuidance: "Use standard software engineering terminology and keep recognized technical terms/acronyms (API, SDK, latency, PR, CI/CD, sprint, bug, deployment, database) natural and accurate.",
            searchKeywords: ["cntt", "it", "software", "phan mem", "lap trinh", "dev", "developer", "engineering", "code", "api", "backend", "frontend", "mobile", "qa", "testing"]
        ),
        TranslationDomain(
            id: "ai_data",
            category: .technology,
            displayName: "AI, Data Science & Analytics",
            shortLabel: "AI / Data",
            englishName: "Artificial Intelligence, Machine Learning & Data Analytics",
            subtitle: "LLM, training, pipeline, ETL, BI, model inference",
            promptGuidance: "Use accurate AI, machine learning, and data engineering terminology (LLM, fine-tuning, inference, token, embedding, RAG, dataset, ETL, data warehouse, BI).",
            searchKeywords: ["ai", "ml", "machine learning", "deep learning", "data", "du lieu", "analytics", "llm", "tri tue nhan tao", "rag", "etl", "bi"]
        ),
        TranslationDomain(
            id: "cloud_devops",
            category: .technology,
            displayName: "Cloud, DevOps & Hạ tầng",
            shortLabel: "Cloud / Ops",
            englishName: "Cloud Computing, DevOps & SRE Infrastructure",
            subtitle: "AWS, GCP, Kubernetes, Terraform, SLA, observability",
            promptGuidance: "Apply precise cloud infrastructure, SRE, and DevOps terminology (Kubernetes, container, cluster, ingress, Terraform, CI/CD, failover, SLA/SLO, observability).",
            searchKeywords: ["cloud", "devops", "sre", "ha tang", "infra", "infrastructure", "aws", "gcp", "azure", "k8s", "kubernetes", "docker", "terraform"]
        ),
        TranslationDomain(
            id: "cybersecurity",
            category: .technology,
            displayName: "An ninh mạng & Bảo mật",
            shortLabel: "Bảo mật",
            englishName: "Cybersecurity & Information Security",
            subtitle: "SOC, pentest, IAM, Zero Trust, CVE, compliance",
            promptGuidance: "Use precise cybersecurity and infosec terminology (IAM, RBAC, SSO, zero-trust, vulnerability, CVE, penetration testing, encryption, incident response, SOC).",
            searchKeywords: ["bao mat", "an ninh mang", "security", "cybersecurity", "infosec", "soc", "pentest", "iam", "firewall", "zero trust", "iso 27001"]
        ),
        TranslationDomain(
            id: "erp_sap",
            category: .technology,
            displayName: "ERP, SAP & Hệ thống DN",
            shortLabel: "ERP / SAP",
            englishName: "Enterprise Resource Planning, SAP & Enterprise Systems",
            subtitle: "SAP S/4HANA, Business Partner, FI/CO, MM, SD, site",
            promptGuidance: "Use standard enterprise ERP/SAP terminology accurately (Business Partner, master data, destination site, plant, FI/CO, MM, SD, procurement, ledger, cutover, UAT).",
            searchKeywords: ["erp", "sap", "s4hana", "business partner", "bp", "site", "destination site", "master data", "fiori", "fico", "mm", "sd", "doanh nghiep", "enterprise"]
        ),
        TranslationDomain(
            id: "product_ux",
            category: .technology,
            displayName: "Quản trị sản phẩm & UX/UI",
            shortLabel: "Product / UX",
            englishName: "Product Management & UX/UI Design",
            subtitle: "Roadmap, PRD, wireframe, retention, funnel, A/B test",
            promptGuidance: "Use natural product management and design terminology (roadmap, PRD, user journey, wireframe, prototype, usability, funnel, retention, A/B testing, backlog).",
            searchKeywords: ["product", "pm", "po", "san pham", "ux", "ui", "design", "thiet ke", "figma", "roadmap", "prd", "backlog"]
        ),
        TranslationDomain(
            id: "telecom_network",
            category: .technology,
            displayName: "Viễn thông & Mạng",
            shortLabel: "Viễn thông",
            englishName: "Telecommunications & Networking",
            subtitle: "5G, băng thông, routing, BGP, VoIP, QoS, hạ tầng mạng",
            promptGuidance: "Use accurate telecom and networking terms (bandwidth, throughput, packet loss, routing, BGP, VLAN, VPN, QoS, VoIP, carrier, base station).",
            searchKeywords: ["vien thong", "telecom", "network", "mang", "5g", "routing", "voip", "isp", "bang thong", "bandwidth"]
        ),

        // MARK: - Kinh doanh & Tài chính
        TranslationDomain(
            id: "finance_banking",
            category: .business,
            displayName: "Tài chính, Ngân hàng & Kế toán",
            shortLabel: "Tài chính",
            englishName: "Finance, Banking & Accounting",
            subtitle: "P&L, dòng tiền, kiểm toán, thanh toán, lãi suất, thuế",
            promptGuidance: "Use formal finance, banking, and accounting terminology (P&L, balance sheet, cash flow, EBITDA, reconciliation, audit, settlement, FX, interest rate, VAT/tax).",
            searchKeywords: ["tai chinh", "ngan hang", "ke toan", "finance", "banking", "accounting", "fintech", "audit", "ebitda", "cash flow", "dong tien", "thue"]
        ),
        TranslationDomain(
            id: "investment_crypto",
            category: .business,
            displayName: "Chứng khoán, Đầu tư & Web3",
            shortLabel: "Đầu tư",
            englishName: "Capital Markets, Venture Capital & Web3",
            subtitle: "VC, định giá, M&A, cổ phiếu, thanh khoản, blockchain",
            promptGuidance: "Use accurate investment, capital markets, and Web3 terminology (valuation, term sheet, cap table, M&A, due diligence, liquidity, yield, portfolio, tokenomics, on-chain).",
            searchKeywords: ["chung khoan", "dau tu", "investment", "vc", "quy", "co phieu", "stock", "ma", "crypto", "web3", "blockchain", "defi"]
        ),
        TranslationDomain(
            id: "insurance",
            category: .business,
            displayName: "Bảo hiểm & Quản trị rủi ro",
            shortLabel: "Bảo hiểm",
            englishName: "Insurance, Underwriting & Risk Management",
            subtitle: "Bồi thường, thẩm định, hợp đồng bảo hiểm, tái bảo hiểm",
            promptGuidance: "Use accurate insurance and risk terminology (policyholder, premium, underwriting, claim settlement, deductible, coverage limit, actuarial, reinsurance, compliance).",
            searchKeywords: ["bao hiem", "insurance", "rui ro", "risk", "claim", "boi thuong", "tham dinh", "underwriting", "actuary"]
        ),
        TranslationDomain(
            id: "marketing_growth",
            category: .business,
            displayName: "Marketing & Truyền thông",
            shortLabel: "Marketing",
            englishName: "Marketing, Branding & Growth",
            subtitle: "Campaign, ROAS, CAC, SEO/SEM, branding, PR",
            promptGuidance: "Use natural marketing and growth terminology (campaign, positioning, conversion rate, CAC, LTV, ROAS, CTR, funnel, brand awareness, omnichannel).",
            searchKeywords: ["marketing", "truyen thong", "quang cao", "pr", "brand", "thuong hieu", "seo", "ads", "growth", "campaign", "content"]
        ),
        TranslationDomain(
            id: "sales_b2b",
            category: .business,
            displayName: "Kinh doanh, Bán hàng & B2B",
            shortLabel: "Sales / B2B",
            englishName: "B2B Sales, Partnerships & Account Management",
            subtitle: "Pipeline, báo giá, RFP, SLA, key account, gia hạn",
            promptGuidance: "Use persuasive, clear B2B commercial terminology (pipeline, lead qualification, RFP, quotation, margin, SLA, account management, renewal, upsell, stakeholder).",
            searchKeywords: ["sales", "ban hang", "kinh doanh", "b2b", "crm", "khach hang", "doi tac", "partnership", "account", "bao gia", "rfp"]
        ),
        TranslationDomain(
            id: "ecommerce_retail",
            category: .business,
            displayName: "Thương mại điện tử & Bán lẻ",
            shortLabel: "TMĐT",
            englishName: "E-commerce & Omnichannel Retail",
            subtitle: "SKU, tồn kho, sàn TMĐT, fulfillment, GMV, hoàn đơn",
            promptGuidance: "Use accurate e-commerce and retail terminology (SKU, catalog, GMV, AOV, cart conversion, fulfillment, POS, omnichannel, merchandising, return/refund).",
            searchKeywords: ["tmdt", "thuong mai dien tu", "ecommerce", "ban le", "retail", "sku", "gmv", "fulfillment", "pos", "sieu thi"]
        ),

        // MARK: - Vận hành & Chuỗi cung ứng
        TranslationDomain(
            id: "logistics_supply_chain",
            category: .operations,
            displayName: "Logistics & Xuất nhập khẩu",
            shortLabel: "Logistics",
            englishName: "Logistics, Freight & Supply Chain Management",
            subtitle: "Incoterms, vận đơn, hải quan, kho bãi, 3PL, lead time",
            promptGuidance: "Use standard logistics, freight, and trade terminology (FOB/CIF, Bill of Lading, customs clearance, 3PL, warehouse, WMS, lead time, container, freight forwarder, last-mile).",
            searchKeywords: ["logistics", "xuat nhap khau", "xnk", "chuoi cung ung", "supply chain", "van tai", "hai quan", "kho bai", "incoterms", "fob", "cif", "wms"]
        ),
        TranslationDomain(
            id: "manufacturing_iot",
            category: .operations,
            displayName: "Sản xuất, Nhà máy & IoT",
            shortLabel: "Sản xuất",
            englishName: "Manufacturing, Industrial Operations & IoT",
            subtitle: "BOM, MES, QC/QA, Lean, OEE, bảo trì, dây chuyền",
            promptGuidance: "Use accurate manufacturing and industrial engineering terminology (BOM, MES, OEE, yield rate, defect rate, Lean/Six Sigma, preventive maintenance, production line, tooling).",
            searchKeywords: ["san xuat", "nha may", "factory", "manufacturing", "iot", "bom", "mes", "oee", "qc", "day chuyen", "lean"]
        ),
        TranslationDomain(
            id: "automotive_aviation",
            category: .operations,
            displayName: "Ô tô, Hàng không & Cơ khí",
            shortLabel: "Cơ khí",
            englishName: "Automotive, Aviation & Mechanical Engineering",
            subtitle: "EV, CAD/CAM, OEM, Tier-1, kiểm định an toàn, động lực",
            promptGuidance: "Use precise mechanical, automotive, and aerospace terminology (OEM, Tier-1 supplier, powertrain, EV battery, CAD/CAM, tolerance, safety certification, airworthiness, MRO).",
            searchKeywords: ["o to", "xe hoi", "hang khong", "co khi", "automotive", "aviation", "aerospace", "mechanical", "ev", "oem", "cad"]
        ),
        TranslationDomain(
            id: "energy_esg",
            category: .operations,
            displayName: "Năng lượng, Môi trường & ESG",
            shortLabel: "Năng lượng",
            englishName: "Energy, Renewables & ESG Sustainability",
            subtitle: "Điện mặt trời/gió, lưới điện, Net Zero, tín chỉ carbon",
            promptGuidance: "Use precise energy and sustainability terminology (renewable grid, solar/wind capacity, PPA, ESG reporting, Scope 1/2/3 emissions, carbon credit, Net Zero, decarbonization).",
            searchKeywords: ["nang luong", "moi truong", "esg", "energy", "solar", "wind", "carbon", "net zero", "dien", "xanh", "sustainability"]
        ),

        // MARK: - Chuyên môn & Dịch vụ
        TranslationDomain(
            id: "legal_compliance",
            category: .specialized,
            displayName: "Pháp lý, Hợp đồng & Tuân thủ",
            shortLabel: "Pháp lý",
            englishName: "Legal, Contracts & Regulatory Compliance",
            subtitle: "NDA, điều khoản, bồi thường, sở hữu trí tuệ, GDPR",
            promptGuidance: "Use formal, unambiguous legal and compliance register (indemnification, liability cap, NDA, jurisdiction, governing law, intellectual property, breach, GDPR/privacy compliance).",
            searchKeywords: ["phap ly", "luat", "hop dong", "tuan thu", "legal", "law", "contract", "compliance", "nda", "gdpr", "ip"]
        ),
        TranslationDomain(
            id: "medical_healthcare",
            category: .specialized,
            displayName: "Y tế, Dược phẩm & Sức khỏe",
            shortLabel: "Y tế / Dược",
            englishName: "Healthcare, Clinical Medicine & Pharmaceuticals",
            subtitle: "Lâm sàng, phác đồ, xét nghiệm, dược phẩm, hồ sơ bệnh án",
            promptGuidance: "Use precise medical, clinical, and pharmaceutical terminology (diagnosis, clinical trial, dosage, contraindication, EHR/EMR, triage, pathology, FDA/GMP compliance).",
            searchKeywords: ["y te", "duoc", "suc khoe", "benh vien", "bac si", "medical", "healthcare", "pharma", "clinical", "biotech"]
        ),
        TranslationDomain(
            id: "construction_realestate",
            category: .specialized,
            displayName: "Xây dựng, Kiến trúc & BĐS",
            shortLabel: "Xây dựng",
            englishName: "Construction, Architecture & Real Estate",
            subtitle: "BIM, đấu thầu, nghiệm thu, mặt bằng, kết cấu, MEP",
            promptGuidance: "Use standard AEC and real estate terminology (BIM, MEP, structural engineering, tender/bidding, site handover, acceptance inspection, zoning, cap rate, lease agreement).",
            searchKeywords: ["xay dung", "kien truc", "bds", "bat dong san", "construction", "architecture", "real estate", "bim", "mep", "nghiem thu", "thau"]
        ),
        TranslationDomain(
            id: "hr_recruiting",
            category: .specialized,
            displayName: "Nhân sự, Tuyển dụng & Đào tạo",
            shortLabel: "Nhân sự",
            englishName: "Human Resources, Talent Acquisition & L&D",
            subtitle: "Phỏng vấn, KPI/OKR, lương thưởng, onboarding, giữ chân",
            promptGuidance: "Use natural HR and people operations terminology (headcount, onboarding, probation, compensation & benefits, OKR/KPI, performance review, retention, talent pipeline).",
            searchKeywords: ["nhan su", "hr", "tuyen dung", "dao tao", "recruiting", "talent", "payroll", "okr", "kpi", "onboarding", "ld"]
        ),
        TranslationDomain(
            id: "education_academic",
            category: .specialized,
            displayName: "Giáo dục, Học thuật & Nghiên cứu",
            shortLabel: "Giáo dục",
            englishName: "Education, EdTech & Academic Research",
            subtitle: "Giáo trình, nghiên cứu, peer-review, đánh giá học tập",
            promptGuidance: "Use clear academic and educational terminology (curriculum, syllabus, pedagogy, learning outcomes, peer review, methodology, LMS, accreditation, grant).",
            searchKeywords: ["giao duc", "hoc thuat", "nghien cuu", "edtech", "education", "academic", "research", "dai hoc", "dao tao", "lms"]
        ),
        TranslationDomain(
            id: "gaming_media",
            category: .specialized,
            displayName: "Game, Giải trí & Media",
            shortLabel: "Game / Media",
            englishName: "Gaming, Entertainment & Digital Media",
            subtitle: "Gameplay, monetization, live-ops, engine, sản xuất nội dung",
            promptGuidance: "Use authentic gaming and media production terminology (gameplay loop, monetization, live-ops, matchmaking, frame rate, shader, post-production, licensing, distribution).",
            searchKeywords: ["game", "gaming", "giai tri", "media", "phim", "nhac", "liveops", "unity", "unreal", "entertainment"]
        ),
        TranslationDomain(
            id: "hospitality_travel",
            category: .specialized,
            displayName: "Du lịch, Khách sạn & F&B",
            shortLabel: "Du lịch",
            englishName: "Hospitality, Travel & Food & Beverage",
            subtitle: "Đặt phòng, OTA, công suất phòng, vận hành chuỗi F&B",
            promptGuidance: "Use standard hospitality, tourism, and F&B terminology (occupancy rate, RevPAR, OTA, concierge, check-in/out, franchise, central kitchen, food safety HACCP).",
            searchKeywords: ["du lich", "khach san", "nha hang", "fb", "hospitality", "travel", "hotel", "tourism", "ota", "booking"]
        ),
        TranslationDomain(
            id: "agriculture_food",
            category: .specialized,
            displayName: "Nông nghiệp & Thực phẩm",
            shortLabel: "Nông nghiệp",
            englishName: "Agriculture, AgTech & Food Processing",
            subtitle: "Chuỗi lạnh, VietGAP/GlobalGAP, truy xuất nguồn gốc, chế biến",
            promptGuidance: "Use accurate agriculture, food safety, and AgTech terminology (cold chain, traceability, yield, irrigation, VietGAP/GlobalGAP, HACCP, processing plant, export quarantine).",
            searchKeywords: ["nong nghiep", "thuc pham", "agtech", "agriculture", "food", "globalgap", "truy xuat", "chuoi lanh"]
        )
    ]
}
